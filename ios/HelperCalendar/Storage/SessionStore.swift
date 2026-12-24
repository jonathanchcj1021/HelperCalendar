import Foundation

@MainActor
final class SessionStore: ObservableObject {
    static let shared = SessionStore()

    @Published private(set) var session: SessionState?
    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: languageKey) }
    }
    @Published var lastHouseholdId: String {
        didSet { UserDefaults.standard.set(lastHouseholdId, forKey: householdKey) }
    }

    private let sessionKey = "helpercalendar.session"
    private let languageKey = "helpercalendar.language"
    private let householdKey = "helpercalendar.household"

    private init() {
        if let data = UserDefaults.standard.data(forKey: sessionKey),
           let decoded = try? JSONDecoder().decode(SessionState.self, from: data) {
            session = decoded
        } else {
            session = nil
        }
        if let raw = UserDefaults.standard.string(forKey: languageKey),
           let stored = AppLanguage(rawValue: raw) {
            language = stored
        } else if Locale.preferredLanguages.first?.hasPrefix("zh") == true {
            language = .zhHant
        } else {
            language = .en
        }
        lastHouseholdId = UserDefaults.standard.string(forKey: householdKey) ?? ""
    }

    func save(_ session: SessionState) {
        self.session = session
        lastHouseholdId = session.householdId
        if let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: sessionKey)
        }
    }

    func clear() {
        session = nil
        UserDefaults.standard.removeObject(forKey: sessionKey)
        WeekCache.shared.clear()
    }
}
