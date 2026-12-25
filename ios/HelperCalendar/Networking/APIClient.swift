import Foundation
import Network

protocol ConnectivityMonitoring: AnyObject {
    var isOnline: Bool { get }
    @discardableResult
    func addObserver(_ handler: @escaping (Bool) -> Void) -> UUID
    func removeObserver(_ id: UUID)
}

@MainActor
protocol WeekAPIClient: AnyObject {
    var isOffline: Bool { get }
    func getWeek(weekStart: String?) async throws -> WeekResponse
    func mutatePlan(_ payload: [String: Any]) async throws
    func subscribeToPlanChanges(onChange: @escaping () -> Void)
    func unsubscribeFromPlanChanges()
}

@MainActor
protocol SalaryAPIClient: AnyObject {
    var isOffline: Bool { get }
    func getSalary(year: Int) async throws -> SalaryYearResponse
    func mutateSalary(_ payload: [String: Any]) async throws
    func uploadSalaryReceipt(payMonth: String, data: Data, contentType: String, fileName: String) async throws
}

final class NetworkMonitor: ConnectivityMonitoring {
    static let shared = NetworkMonitor()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "helpercalendar.network")
    private let lock = NSLock()
    private var online = true
    private var observers: [UUID: (Bool) -> Void] = [:]

    var isOnline: Bool {
        lock.lock()
        defer { lock.unlock() }
        return online
    }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let nextOnline = path.status == .satisfied
            self.lock.lock()
            self.online = nextOnline
            let handlers = Array(self.observers.values)
            self.lock.unlock()
            DispatchQueue.main.async {
                handlers.forEach { $0(nextOnline) }
            }
        }
        monitor.start(queue: queue)
    }

    @discardableResult
    func addObserver(_ handler: @escaping (Bool) -> Void) -> UUID {
        let id = UUID()
        lock.lock()
        observers[id] = handler
        lock.unlock()
        return id
    }

    func removeObserver(_ id: UUID) {
        lock.lock()
        observers[id] = nil
        lock.unlock()
    }
}

@MainActor
final class APIClient: WeekAPIClient, SalaryAPIClient {
    static let shared = APIClient()

    private let session: URLSession
    private let cache: WeekCache
    private let monitor: NetworkMonitor
    private var realtimeTask: URLSessionWebSocketTask?
    private var heartbeatTask: Task<Void, Never>?
    private var receiveTask: Task<Void, Never>?
    private var realtimeRef = 1

    init(
        session: URLSession = .shared,
        cache: WeekCache = .shared,
        monitor: NetworkMonitor = .shared
    ) {
        self.session = session
        self.cache = cache
        self.monitor = monitor
    }

    var isOffline: Bool { !monitor.isOnline }

    func createHousehold(pin: String) async throws -> CreateHouseholdResponse {
        try await post(
            path: "create-household",
            body: ["pin": pin],
            authorized: false
        )
    }

    func joinHousehold(mode: UserRole, secret: String, householdId: String) async throws -> JoinHouseholdResponse {
        try await post(
            path: "join-household",
            body: [
                "mode": mode.rawValue,
                "secret": secret,
                "household_id": householdId,
            ],
            authorized: false
        )
    }

    func rotateHelperCode() async throws -> RotateHelperCodeResponse {
        try refuseIfOffline()
        return try await post(path: "rotate-helper-code", body: [:], authorized: true)
    }

    func logout() async throws {
        try refuseIfOffline()
        let _: EmptyJSON = try await post(path: "logout", body: [:], authorized: true)
    }

    func getWeek(weekStart: String?) async throws -> WeekResponse {
        var body: [String: String] = [:]
        if let weekStart, !weekStart.isEmpty {
            body["week_start"] = weekStart
        }
        do {
            let (decoded, data): (WeekResponse, Data) = try await postRaw(
                path: "get-week",
                body: body,
                authorized: true
            )
            cache.save(data)
            return decoded
        } catch {
            if isOffline, let cached = cache.loadWeek() {
                return cached
            }
            throw error
        }
    }

    func mutatePlan(_ payload: [String: Any]) async throws {
        try refuseIfOffline()
        let _: EmptyJSON = try await post(path: "mutate-plan", body: payload, authorized: true)
    }

    func getSalary(year: Int) async throws -> SalaryYearResponse {
        try refuseIfOffline()
        return try await post(path: "get-salary", body: ["year": year], authorized: true)
    }

    func mutateSalary(_ payload: [String: Any]) async throws {
        try refuseIfOffline()
        let _: EmptyJSON = try await post(path: "mutate-salary", body: payload, authorized: true)
    }

    func uploadSalaryReceipt(payMonth: String, data: Data, contentType: String, fileName: String) async throws {
        try refuseIfOffline()
        guard let base = AppConfig.functionsBaseURL else { throw APIClientError.invalidURL }
        let url = base.appendingPathComponent("upload-salary-receipt")
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Correlation-ID")
        request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        guard let token = SessionStore.shared.session?.sessionToken else {
            throw APIClientError.unauthenticated
        }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        var body = Data()
        body.append("--\(boundary)\r\n")
        body.append("Content-Disposition: form-data; name=\"pay_month\"\r\n\r\n")
        body.append("\(payMonth)\r\n")
        body.append("--\(boundary)\r\n")
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n")
        body.append("Content-Type: \(contentType)\r\n\r\n")
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n")
        request.httpBody = body
        let (responseData, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200...299).contains(status) {
            if let errorBody = try? JSONDecoder().decode(APIErrorBody.self, from: responseData) {
                throw APIClientError.server(code: errorBody.code, message: errorBody.message)
            }
            throw APIClientError.server(code: "HTTP_\(status)", message: "Request failed")
        }
    }

    func subscribeToPlanChanges(onChange: @escaping () -> Void) {
        unsubscribeFromPlanChanges()
        guard let url = AppConfig.realtimeURL else { return }
        let task = session.webSocketTask(with: url)
        realtimeTask = task
        task.resume()
        sendRealtimeJoin()
        receiveTask = Task { [weak self] in
            await self?.listenForRealtime(onChange: onChange)
        }
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                self?.sendHeartbeat()
            }
        }
    }

    func unsubscribeFromPlanChanges() {
        heartbeatTask?.cancel()
        receiveTask?.cancel()
        heartbeatTask = nil
        receiveTask = nil
        realtimeTask?.cancel(with: .goingAway, reason: nil)
        realtimeTask = nil
    }

    private func refuseIfOffline() throws {
        if isOffline {
            throw APIClientError.offline
        }
    }

    private func post<T: Decodable>(path: String, body: [String: Any], authorized: Bool) async throws -> T {
        let (decoded, _): (T, Data) = try await postRaw(path: path, body: body, authorized: authorized)
        return decoded
    }

    private func postRaw<T: Decodable>(path: String, body: [String: Any], authorized: Bool) async throws -> (T, Data) {
        guard let base = AppConfig.functionsBaseURL else { throw APIClientError.invalidURL }
        let url = base.appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Correlation-ID")
        request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        if authorized {
            guard let token = SessionStore.shared.session?.sessionToken else {
                throw APIClientError.unauthenticated
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else {
            request.setValue("Bearer \(AppConfig.supabaseAnonKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200...299).contains(status) {
            if let errorBody = try? JSONDecoder().decode(APIErrorBody.self, from: data) {
                throw APIClientError.server(code: errorBody.code, message: errorBody.message)
            }
            throw APIClientError.server(code: "HTTP_\(status)", message: "Request failed")
        }
        do {
            let decoded = try JSONDecoder().decode(T.self, from: data)
            return (decoded, data)
        } catch {
            if T.self == EmptyJSON.self, let empty = EmptyJSON() as? T {
                return (empty, data)
            }
            throw APIClientError.decoding
        }
    }

    private func sendRealtimeJoin() {
        realtimeRef += 1
        let payload: [String: Any] = [
            "topic": "realtime:public",
            "event": "phx_join",
            "payload": [
                "config": [
                    "postgres_changes": [
                        ["event": "*", "schema": "public", "table": "tasks"],
                        ["event": "*", "schema": "public", "table": "task_completions"],
                        ["event": "*", "schema": "public", "table": "meals"],
                        ["event": "*", "schema": "public", "table": "notes"],
                    ],
                ],
            ],
            "ref": "\(realtimeRef)",
        ]
        sendJSON(payload)
    }

    private func sendHeartbeat() {
        realtimeRef += 1
        sendJSON([
            "topic": "phoenix",
            "event": "heartbeat",
            "payload": [:],
            "ref": "\(realtimeRef)",
        ])
    }

    private func sendJSON(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return }
        realtimeTask?.send(.string(text)) { _ in }
    }

    private func listenForRealtime(onChange: @escaping () -> Void) async {
        while !Task.isCancelled {
            guard let task = realtimeTask else { return }
            do {
                let message = try await task.receive()
                switch message {
                case .string(let text):
                    if text.contains("postgres_changes") || text.contains("INSERT") || text.contains("UPDATE") || text.contains("DELETE") {
                        onChange()
                    }
                case .data:
                    onChange()
                @unknown default:
                    break
                }
            } catch {
                return
            }
        }
    }
}

private extension Data {
    mutating func append(_ string: String) {
        if let data = string.data(using: .utf8) {
            append(data)
        }
    }
}

private struct EmptyJSON: Decodable {
    init() {}
    init(from decoder: Decoder) throws {}
}
