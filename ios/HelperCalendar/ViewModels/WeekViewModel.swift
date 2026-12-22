import Foundation

@MainActor
final class WeekViewModel: ObservableObject {
    @Published var weekStart: String = ""
    @Published var selectedDate: String = ""
    @Published var tasks: [WeekTask] = []
    @Published var meals: [WeekMeal] = []
    @Published var isOffline = false
    @Published var errorMessage: String?

    @Published var notes: [WeekNote] = []
    @Published var weekPlanId: String = ""
    @Published var role: UserRole = .employer
    @Published var isLoading = false

    private let api: APIClient
    private let sessionStore: SessionStore
    private var pollTask: Task<Void, Never>?
    private var networkObserverId: UUID?

    nonisolated static func canEditPlan(role: UserRole) -> Bool {
        role == .employer
    }

    var canEditPlan: Bool {
        Self.canEditPlan(role: role)
    }

    var canWrite: Bool {
        !isOffline
    }

    var selectedTasks: [WeekTask] {
        tasks.filter { $0.date == selectedDate }
    }

    var selectedMeals: [WeekMeal] {
        meals.filter { $0.date == selectedDate }.sorted { lhs, rhs in
            slotOrder(lhs.slot) < slotOrder(rhs.slot)
        }
    }

    var selectedNotes: [WeekNote] {
        notes.filter { $0.noteDate == selectedDate }
    }

    var weekDates: [String] {
        WeekCalendar.datesInWeek(starting: weekStart)
    }

    init(api: APIClient? = nil, sessionStore: SessionStore? = nil) {
        let resolvedAPI = api ?? .shared
        let resolvedStore = sessionStore ?? .shared
        self.api = resolvedAPI
        self.sessionStore = resolvedStore
        self.role = resolvedStore.session?.role ?? .employer
        self.weekStart = WeekCalendar.mondayStart()
        self.selectedDate = WeekCalendar.todayString()
        if !WeekCalendar.datesInWeek(starting: weekStart).contains(selectedDate) {
            selectedDate = weekStart
        }
        networkObserverId = NetworkMonitor.shared.addObserver { [weak self] online in
            Task { @MainActor in
                self?.isOffline = !online
            }
        }
        isOffline = resolvedAPI.isOffline
    }

    func startVisibleSession() async {
        role = sessionStore.session?.role ?? role
        await loadWeek()
        api.subscribeToPlanChanges { [weak self] in
            Task { @MainActor in
                await self?.loadWeek(silent: true)
            }
        }
        startPolling()
    }

    func stopVisibleSession() {
        pollTask?.cancel()
        pollTask = nil
        api.unsubscribeFromPlanChanges()
        if let networkObserverId {
            NetworkMonitor.shared.removeObserver(networkObserverId)
            self.networkObserverId = nil
        }
    }

    func loadWeek(silent: Bool = false) async {
        if !silent { isLoading = true }
        defer { if !silent { isLoading = false } }
        isOffline = api.isOffline
        do {
            let week = try await api.getWeek(weekStart: weekStart.isEmpty ? nil : weekStart)
            apply(week)
            errorMessage = isOffline ? L10n.t("error.offline_cached", language: sessionStore.language) : nil
        } catch {
            if let cached = WeekCache.shared.loadWeek() {
                apply(cached)
                isOffline = true
                errorMessage = L10n.t("error.offline_cached", language: sessionStore.language)
            } else {
                errorMessage = L10n.t("error.load_week", language: sessionStore.language)
            }
        }
    }

    func selectDate(_ date: String) {
        selectedDate = date
    }

    func toggleTask(_ task: WeekTask) async {
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return
        }
        await mutate([
            "action": "toggle_task",
            "task_id": task.id,
            "date": task.date,
            "completed": !task.completed,
        ])
    }

    func toggleMeal(_ meal: WeekMeal) async {
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return
        }
        await mutate([
            "action": "toggle_meal",
            "meal_id": meal.id,
            "cooked": !meal.cooked,
        ])
    }

    func addNote(_ text: String) async {
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await mutate([
            "action": "add_note",
            "note_date": selectedDate,
            "original_text": trimmed,
        ])
    }

    func saveTask(id: String?, text: String, repeatsWeekly: Bool, repeatDays: [Bool]) async {
        guard canEditPlan else { return }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return
        }
        var payload: [String: Any] = [
            "action": "upsert_task",
            "original_text": text,
            "repeats_weekly": repeatsWeekly,
            "repeat_days": repeatDays,
            "task_date": selectedDate,
        ]
        if let id { payload["id"] = id }
        await mutate(payload)
    }

    func deleteTask(_ task: WeekTask) async {
        guard canEditPlan else { return }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return
        }
        await mutate([
            "action": "delete_task",
            "task_id": task.id,
        ])
    }

    func saveMeal(slot: MealSlot, dish: String, notes: String, mealTime: String?) async {
        guard canEditPlan else { return }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return
        }
        var payload: [String: Any] = [
            "action": "upsert_meal",
            "week_plan_id": weekPlanId,
            "meal_date": selectedDate,
            "meal_slot": slot.rawValue,
            "dish_original": dish,
            "notes_original": notes,
        ]
        if let mealTime, !mealTime.isEmpty {
            payload["meal_time"] = mealTime
        }
        await mutate(payload)
    }

    private func mutate(_ payload: [String: Any]) async {
        do {
            try await api.mutatePlan(payload)
            await loadWeek(silent: true)
        } catch APIClientError.offline {
            isOffline = true
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? L10n.t("error.save_failed", language: sessionStore.language)
        }
    }

    private func apply(_ week: WeekResponse) {
        weekPlanId = week.weekPlanId
        weekStart = week.weekStart
        role = week.role
        tasks = week.tasks
        meals = week.meals
        notes = week.notes
        if selectedDate.isEmpty || !WeekCalendar.datesInWeek(starting: weekStart).contains(selectedDate) {
            selectedDate = WeekCalendar.datesInWeek(starting: weekStart).contains(WeekCalendar.todayString())
                ? WeekCalendar.todayString()
                : weekStart
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled else { return }
                await self?.loadWeek(silent: true)
            }
        }
    }

    private func slotOrder(_ slot: MealSlot) -> Int {
        switch slot {
        case .breakfast: return 0
        case .lunch: return 1
        case .dinner: return 2
        }
    }
}
