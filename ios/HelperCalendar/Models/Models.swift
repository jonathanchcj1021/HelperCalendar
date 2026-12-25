import Foundation

enum UserRole: String, Codable { case employer, helper }
enum MealSlot: String, Codable { case breakfast, lunch, dinner }

struct CopyMealPair: Equatable {
    let source: String
    let target: String
}

struct SessionState: Codable {
    let sessionToken: String
    let role: UserRole
    let householdId: String
    let householdCode: String?

    init(sessionToken: String, role: UserRole, householdId: String, householdCode: String? = nil) {
        self.sessionToken = sessionToken
        self.role = role
        self.householdId = householdId
        self.householdCode = householdCode
    }
}

struct WeekTask: Codable, Identifiable, Equatable {
    let id: String
    let date: String
    let originalText: String
    let textZhHant: String?
    let textEn: String?
    let translationFailed: Bool
    let completed: Bool
    let repeatsWeekly: Bool?
    let repeatDays: [Bool]?
    let taskDate: String?
    let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case id, date, completed
        case originalText = "original_text"
        case textZhHant = "text_zh_hant"
        case textEn = "text_en"
        case translationFailed = "translation_failed"
        case repeatsWeekly = "repeats_weekly"
        case repeatDays = "repeat_days"
        case taskDate = "task_date"
        case sortOrder = "sort_order"
    }

    init(
        id: String,
        date: String,
        originalText: String,
        textZhHant: String?,
        textEn: String?,
        translationFailed: Bool,
        completed: Bool,
        repeatsWeekly: Bool? = nil,
        repeatDays: [Bool]? = nil,
        taskDate: String? = nil,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.date = date
        self.originalText = originalText
        self.textZhHant = textZhHant
        self.textEn = textEn
        self.translationFailed = translationFailed
        self.completed = completed
        self.repeatsWeekly = repeatsWeekly
        self.repeatDays = repeatDays
        self.taskDate = taskDate
        self.sortOrder = sortOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        date = try container.decode(String.self, forKey: .date)
        originalText = try container.decode(String.self, forKey: .originalText)
        textZhHant = try container.decodeIfPresent(String.self, forKey: .textZhHant)
        textEn = try container.decodeIfPresent(String.self, forKey: .textEn)
        translationFailed = try container.decodeIfPresent(Bool.self, forKey: .translationFailed) ?? false
        completed = try container.decodeIfPresent(Bool.self, forKey: .completed) ?? false
        repeatsWeekly = try container.decodeIfPresent(Bool.self, forKey: .repeatsWeekly)
        repeatDays = try container.decodeIfPresent([Bool].self, forKey: .repeatDays)
        taskDate = try container.decodeIfPresent(String.self, forKey: .taskDate)
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
    }

    func withCompleted(_ completed: Bool) -> WeekTask {
        WeekTask(
            id: id,
            date: date,
            originalText: originalText,
            textZhHant: textZhHant,
            textEn: textEn,
            translationFailed: translationFailed,
            completed: completed,
            repeatsWeekly: repeatsWeekly,
            repeatDays: repeatDays,
            taskDate: taskDate,
            sortOrder: sortOrder
        )
    }

    func withSortOrder(_ sortOrder: Int) -> WeekTask {
        WeekTask(
            id: id,
            date: date,
            originalText: originalText,
            textZhHant: textZhHant,
            textEn: textEn,
            translationFailed: translationFailed,
            completed: completed,
            repeatsWeekly: repeatsWeekly,
            repeatDays: repeatDays,
            taskDate: taskDate,
            sortOrder: sortOrder
        )
    }
}

struct WeekMeal: Codable, Identifiable, Equatable {
    let id: String
    let date: String
    let slot: MealSlot
    let dishOriginal: String
    let dishZhHant: String?
    let dishEn: String?
    let notesOriginal: String
    let notesZhHant: String?
    let notesEn: String?
    let mealTime: String?
    let cooked: Bool
    let translationFailed: Bool
    let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case id, cooked
        case date = "meal_date"
        case slot = "meal_slot"
        case dishOriginal = "dish_original"
        case dishZhHant = "dish_zh_hant"
        case dishEn = "dish_en"
        case notesOriginal = "notes_original"
        case notesZhHant = "notes_zh_hant"
        case notesEn = "notes_en"
        case mealTime = "meal_time"
        case translationFailed = "translation_failed"
        case sortOrder = "sort_order"
    }

    init(
        id: String,
        date: String,
        slot: MealSlot,
        dishOriginal: String,
        dishZhHant: String?,
        dishEn: String?,
        notesOriginal: String,
        notesZhHant: String? = nil,
        notesEn: String? = nil,
        mealTime: String?,
        cooked: Bool,
        translationFailed: Bool,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.date = date
        self.slot = slot
        self.dishOriginal = dishOriginal
        self.dishZhHant = dishZhHant
        self.dishEn = dishEn
        self.notesOriginal = notesOriginal
        self.notesZhHant = notesZhHant
        self.notesEn = notesEn
        self.mealTime = mealTime
        self.cooked = cooked
        self.translationFailed = translationFailed
        self.sortOrder = sortOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        date = try container.decode(String.self, forKey: .date)
        slot = try container.decode(MealSlot.self, forKey: .slot)
        dishOriginal = try container.decode(String.self, forKey: .dishOriginal)
        dishZhHant = try container.decodeIfPresent(String.self, forKey: .dishZhHant)
        dishEn = try container.decodeIfPresent(String.self, forKey: .dishEn)
        notesOriginal = try container.decodeIfPresent(String.self, forKey: .notesOriginal) ?? ""
        notesZhHant = try container.decodeIfPresent(String.self, forKey: .notesZhHant)
        notesEn = try container.decodeIfPresent(String.self, forKey: .notesEn)
        mealTime = try container.decodeIfPresent(String.self, forKey: .mealTime)
        cooked = try container.decodeIfPresent(Bool.self, forKey: .cooked) ?? false
        translationFailed = try container.decodeIfPresent(Bool.self, forKey: .translationFailed) ?? false
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
    }

    func withSortOrder(_ sortOrder: Int) -> WeekMeal {
        WeekMeal(
            id: id,
            date: date,
            slot: slot,
            dishOriginal: dishOriginal,
            dishZhHant: dishZhHant,
            dishEn: dishEn,
            notesOriginal: notesOriginal,
            notesZhHant: notesZhHant,
            notesEn: notesEn,
            mealTime: mealTime,
            cooked: cooked,
            translationFailed: translationFailed,
            sortOrder: sortOrder
        )
    }
}

struct WeekNote: Codable, Identifiable, Equatable {
    let id: String
    let noteDate: String
    let taskId: String?
    let mealId: String?
    let originalText: String
    let textZhHant: String?
    let textEn: String?
    let translationFailed: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case noteDate = "note_date"
        case taskId = "task_id"
        case mealId = "meal_id"
        case originalText = "original_text"
        case textZhHant = "text_zh_hant"
        case textEn = "text_en"
        case translationFailed = "translation_failed"
    }
}

struct WeekResponse: Codable {
    let weekPlanId: String
    let weekStart: String
    let role: UserRole
    let householdCode: String?
    let tasks: [WeekTask]
    let meals: [WeekMeal]
    let notes: [WeekNote]

    enum CodingKeys: String, CodingKey {
        case role, tasks, meals, notes
        case weekPlanId = "week_plan_id"
        case weekStart = "week_start"
        case householdCode = "household_code"
    }

    init(
        weekPlanId: String,
        weekStart: String,
        role: UserRole,
        householdCode: String? = nil,
        tasks: [WeekTask],
        meals: [WeekMeal],
        notes: [WeekNote]
    ) {
        self.weekPlanId = weekPlanId
        self.weekStart = weekStart
        self.role = role
        self.householdCode = householdCode
        self.tasks = tasks
        self.meals = meals
        self.notes = notes
    }
}

struct CreateHouseholdResponse: Codable {
    let sessionToken: String
    let role: UserRole
    let householdId: String
    let householdCode: String?
    let helperCode: String

    enum CodingKeys: String, CodingKey {
        case role
        case sessionToken = "session_token"
        case householdId = "household_id"
        case householdCode = "household_code"
        case helperCode = "helper_code"
    }
}

struct JoinHouseholdResponse: Codable {
    let sessionToken: String
    let role: UserRole
    let householdId: String
    let householdCode: String?

    enum CodingKeys: String, CodingKey {
        case role
        case sessionToken = "session_token"
        case householdId = "household_id"
        case householdCode = "household_code"
    }
}

struct RotateHelperCodeResponse: Codable {
    let helperCode: String

    enum CodingKeys: String, CodingKey {
        case helperCode = "helper_code"
    }
}

struct SalaryReceipt: Codable, Identifiable, Equatable {
    let id: String
    let url: String
    let contentType: String

    enum CodingKeys: String, CodingKey {
        case id, url
        case contentType = "content_type"
    }
}

struct SalaryPayment: Codable, Identifiable, Equatable {
    let id: String
    let payMonth: String
    let amountHkd: String
    let paidOn: String
    let note: String
    let receipts: [SalaryReceipt]

    enum CodingKeys: String, CodingKey {
        case id, note, receipts
        case payMonth = "pay_month"
        case amountHkd = "amount_hkd"
        case paidOn = "paid_on"
    }
}

struct SalaryYearResponse: Codable, Equatable {
    let year: Int
    let payments: [SalaryPayment]
}

struct APIErrorBody: Codable {
    let code: String
    let message: String
    let correlationId: String?

    enum CodingKeys: String, CodingKey {
        case code, message
        case correlationId = "correlation_id"
    }
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case zhHant = "zh-Hant"
    case en = "en"

    var id: String { rawValue }
}

enum APIClientError: LocalizedError {
    case offline
    case unauthenticated
    case server(code: String, message: String)
    case decoding
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .offline:
            return "offline"
        case .unauthenticated:
            return "unauthenticated"
        case .server:
            return "server"
        case .decoding:
            return "decoding"
        case .invalidURL:
            return "invalid_url"
        }
    }
}

enum WeekCalendar {
    static let posix = Locale(identifier: "en_US_POSIX")

    static func formatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = posix
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    static func mondayStart(for date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = TimeZone.current
        let weekday = calendar.component(.weekday, from: date)
        let daysFromMonday = weekday == 1 ? 6 : weekday - 2
        let monday = calendar.date(byAdding: .day, value: -daysFromMonday, to: calendar.startOfDay(for: date)) ?? date
        return formatter().string(from: monday)
    }

    static func datesInWeek(starting weekStart: String) -> [String] {
        let formatter = formatter()
        guard let start = formatter.date(from: weekStart) else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        return (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return formatter.string(from: day)
        }
    }

    static func todayString() -> String {
        formatter().string(from: Date())
    }

    static func weekdayIndexMonday0(for isoDate: String) -> Int {
        let formatter = formatter()
        guard let date = formatter.date(from: isoDate) else { return 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 ? 6 : weekday - 2
    }

    static func progressLabel(for isoDate: String, language: AppLanguage) -> String {
        let formatter = formatter()
        guard let date = formatter.date(from: isoDate) else { return isoDate }
        let display = DateFormatter()
        display.calendar = Calendar(identifier: .gregorian)
        display.timeZone = TimeZone.current
        display.locale = Locale(identifier: language == .zhHant ? "zh_Hant" : "en_US")
        display.dateFormat = language == .zhHant ? "EEEE M月d日" : "EEEE d MMM"
        return display.string(from: date)
    }
}

extension WeekTask {
    func displayText(language: AppLanguage) -> String {
        LocalizedContent.text(
            original: originalText,
            zhHant: textZhHant,
            en: textEn,
            failed: translationFailed,
            language: language
        )
    }
}

extension WeekMeal {
    func displayDish(language: AppLanguage) -> String {
        LocalizedContent.text(
            original: dishOriginal,
            zhHant: dishZhHant,
            en: dishEn,
            failed: translationFailed,
            language: language
        )
    }

    func displayNotes(language: AppLanguage) -> String {
        LocalizedContent.text(
            original: notesOriginal,
            zhHant: notesZhHant,
            en: notesEn,
            failed: translationFailed,
            language: language
        )
    }
}

extension WeekNote {
    func displayText(language: AppLanguage) -> String {
        LocalizedContent.text(
            original: originalText,
            zhHant: textZhHant,
            en: textEn,
            failed: translationFailed,
            language: language
        )
    }
}

enum LocalizedContent {
    static func text(original: String, zhHant: String?, en: String?, failed: Bool, language: AppLanguage) -> String {
        if failed { return original }
        switch language {
        case .zhHant:
            return (zhHant?.isEmpty == false ? zhHant : nil) ?? original
        case .en:
            return (en?.isEmpty == false ? en : nil) ?? original
        }
    }
}
