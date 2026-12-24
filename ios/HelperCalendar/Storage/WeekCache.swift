import Foundation

protocol WeekCaching: AnyObject {
    func loadWeek() -> WeekResponse?
}

final class WeekCache: WeekCaching {
    static let shared = WeekCache()

    private let fileURL: URL
    private let queue = DispatchQueue(label: "helpercalendar.weekcache")

    private init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("last-week.json")
    }

    func save(_ data: Data) {
        queue.sync {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func load() -> Data? {
        queue.sync {
            try? Data(contentsOf: fileURL)
        }
    }

    func loadWeek() -> WeekResponse? {
        guard let data = load() else { return nil }
        return try? JSONDecoder().decode(WeekResponse.self, from: data)
    }

    func clear() {
        queue.sync {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
