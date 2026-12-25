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
    @Published var isSaving = false
    @Published var householdCode: String = ""

    private let api: WeekAPIClient
    private let sessionStore: SessionStore
    private let cache: WeekCaching
    private let networkMonitor: ConnectivityMonitoring
    private var pollTask: Task<Void, Never>?
    private var networkObserverId: UUID?
    private var pendingTaskCompletions: [String: Bool] = [:]
    private var pendingMealOrders: [String: [String]] = [:]

    nonisolated static func canEditPlan(role: UserRole) -> Bool {
        role == .employer
    }

    nonisolated static func mealSlotForSave(existing: WeekMeal?, requested: MealSlot) -> MealSlot {
        existing?.slot ?? requested
    }

    nonisolated static func pairCopyDates(sourceDates: [String], targetDates: [String]) -> [CopyMealPair]? {
        let sources = Array(Set(sourceDates)).sorted()
        let targets = Array(Set(targetDates)).sorted()
        guard !sources.isEmpty, !targets.isEmpty else { return nil }
        let sourceSet = Set(sources)
        if targets.contains(where: { sourceSet.contains($0) }) { return nil }
        if sources.count == 1 {
            return targets.map { CopyMealPair(source: sources[0], target: $0) }
        }
        guard sources.count == targets.count else { return nil }
        return zip(sources, targets).map { CopyMealPair(source: $0.0, target: $0.1) }
    }

    func meals(on date: String) -> [WeekMeal] {
        meals.filter { $0.date == date }.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return lhs.id < rhs.id
        }
    }

    var canEditPlan: Bool {
        Self.canEditPlan(role: role)
    }

    var canWrite: Bool {
        !isOffline
    }

    var selectedTasks: [WeekTask] {
        tasks.filter { $0.date == selectedDate }.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return lhs.id < rhs.id
        }
    }

    var selectedMeals: [WeekMeal] {
        meals.filter { $0.date == selectedDate }.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            if slotOrder(lhs.slot) != slotOrder(rhs.slot) { return slotOrder(lhs.slot) < slotOrder(rhs.slot) }
            return lhs.id < rhs.id
        }
    }

    var selectedNotes: [WeekNote] {
        notes.filter { $0.noteDate == selectedDate }
    }

    var weekDates: [String] {
        WeekCalendar.datesInWeek(starting: weekStart)
    }

    init(
        api: WeekAPIClient? = nil,
        sessionStore: SessionStore? = nil,
        cache: WeekCaching? = nil,
        networkMonitor: ConnectivityMonitoring? = nil
    ) {
        let resolvedAPI = api ?? APIClient.shared
        let resolvedStore = sessionStore ?? .shared
        let resolvedCache = cache ?? WeekCache.shared
        let resolvedMonitor = networkMonitor ?? NetworkMonitor.shared
        self.api = resolvedAPI
        self.sessionStore = resolvedStore
        self.cache = resolvedCache
        self.networkMonitor = resolvedMonitor
        self.role = resolvedStore.session?.role ?? .employer
        self.weekStart = WeekCalendar.mondayStart()
        self.selectedDate = WeekCalendar.todayString()
        if !WeekCalendar.datesInWeek(starting: weekStart).contains(selectedDate) {
            selectedDate = weekStart
        }
        startNetworkObserver()
    }

    func startVisibleSession() async {
        role = sessionStore.session?.role ?? role
        startNetworkObserver()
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
            networkMonitor.removeObserver(networkObserverId)
            self.networkObserverId = nil
        }
    }

    func loadWeek(silent: Bool = false) async {
        if !silent { isLoading = true }
        defer { if !silent { isLoading = false } }
        isOffline = api.isOffline || !networkMonitor.isOnline
        do {
            let week = try await api.getWeek(weekStart: weekStart.isEmpty ? nil : weekStart)
            apply(week)
            errorMessage = isOffline ? L10n.t("error.offline_cached", language: sessionStore.language) : nil
        } catch {
            isOffline = api.isOffline || !networkMonitor.isOnline
            if isOffline {
                if let cached = cache.loadWeek() {
                    apply(cached)
                    errorMessage = L10n.t("error.offline_cached", language: sessionStore.language)
                } else {
                    errorMessage = L10n.t("error.offline", language: sessionStore.language)
                }
            } else {
                if let cached = cache.loadWeek() {
                    apply(cached)
                }
                errorMessage = localizedLoadError(error)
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
        guard let current = tasks.first(where: { $0.id == task.id && $0.date == task.date }) else { return }
        let nextCompleted = !current.completed
        let key = Self.taskCompletionKey(id: current.id, date: current.date)
        pendingTaskCompletions[key] = nextCompleted
        replaceTask(current.withCompleted(nextCompleted))
        let saved = await mutate([
            "action": "toggle_task",
            "task_id": current.id,
            "date": current.date,
            "completed": nextCompleted,
        ], blocksUI: false)
        if saved {
            pendingTaskCompletions[key] = nil
        } else {
            pendingTaskCompletions[key] = nil
            replaceTask(current)
        }
    }

    @discardableResult
    func reorderTasks(moving sourceId: String, onto targetId: String) async -> Bool {
        guard canEditPlan else { return false }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        }
        let currentIds = selectedTasks.map(\.id)
        guard let nextIds = Self.movedIds(currentIds, moving: sourceId, onto: targetId) else { return false }
        applyTaskOrder(nextIds)
        let saved = await mutate([
            "action": "reorder_tasks",
            "date": selectedDate,
            "task_ids": nextIds,
        ], reload: false)
        if !saved {
            await loadWeek(silent: true)
        }
        return saved
    }

    @discardableResult
    func reorderMeals(moving sourceId: String, onto targetId: String) async -> Bool {
        guard canEditPlan else { return false }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        }
        let currentIds = selectedMeals.map(\.id)
        guard let nextIds = Self.movedIds(currentIds, moving: sourceId, onto: targetId) else { return false }
        pendingMealOrders[selectedDate] = nextIds
        applyMealOrder(nextIds)
        let saved = await mutate([
            "action": "reorder_meals",
            "date": selectedDate,
            "meal_ids": nextIds,
        ], reload: false)
        pendingMealOrders[selectedDate] = nil
        if !saved {
            await loadWeek(silent: true)
        }
        return saved
    }

    func toggleMeal(_ meal: WeekMeal) async {
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return
        }
        _ = await mutate([
            "action": "toggle_meal",
            "meal_id": meal.id,
            "cooked": !meal.cooked,
        ])
    }

    @discardableResult
    func addNote(_ text: String) async -> Bool {
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return await mutate([
            "action": "add_note",
            "note_date": selectedDate,
            "original_text": trimmed,
        ])
    }

    @discardableResult
    func saveTask(id: String?, text: String, repeatsWeekly: Bool, repeatDays: [Bool]) async -> Bool {
        guard canEditPlan else { return false }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        }
        var payload: [String: Any] = [
            "action": "upsert_task",
            "original_text": text,
            "repeats_weekly": repeatsWeekly,
            "repeat_days": repeatDays,
            "task_date": selectedDate,
        ]
        if let id { payload["id"] = id }
        return await mutate(payload)
    }

    @discardableResult
    func deleteTask(_ task: WeekTask) async -> Bool {
        guard canEditPlan else { return false }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        }
        return await mutate([
            "action": "delete_task",
            "task_id": task.id,
        ])
    }

    @discardableResult
    func saveMeal(existing: WeekMeal? = nil, slot: MealSlot, dish: String, notes: String, mealTime: String?) async -> Bool {
        guard canEditPlan else { return false }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        }
        let resolvedSlot = Self.mealSlotForSave(existing: existing, requested: slot)
        let mealDate = existing?.date ?? selectedDate
        var payload: [String: Any] = [
            "action": "upsert_meal",
            "week_plan_id": weekPlanId,
            "meal_date": mealDate,
            "meal_slot": resolvedSlot.rawValue,
            "dish_original": dish,
            "notes_original": notes,
        ]
        if let mealTime, !mealTime.isEmpty {
            payload["meal_time"] = mealTime
        }
        if let existing {
            payload["id"] = existing.id
        }
        return await mutate(payload)
    }

    @discardableResult
    func copyMeals(sourceDates: [String], targetDates: [String]) async -> Bool {
        guard canEditPlan else { return false }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        }
        guard Self.pairCopyDates(sourceDates: sourceDates, targetDates: targetDates) != nil else { return false }
        return await mutate([
            "action": "copy_meals",
            "week_plan_id": weekPlanId,
            "source_dates": sourceDates.sorted(),
            "target_dates": targetDates.sorted(),
            "replace_existing": true,
        ])
    }

    @discardableResult
    func deleteMeal(_ meal: WeekMeal) async -> Bool {
        guard canEditPlan else { return false }
        guard canWrite else {
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        }
        return await mutate([
            "action": "delete_meal",
            "meal_id": meal.id,
        ])
    }

    private func mutate(_ payload: [String: Any], blocksUI: Bool = true, reload: Bool = true) async -> Bool {
        if blocksUI { isSaving = true }
        defer { if blocksUI { isSaving = false } }
        do {
            try await writePlan(payload, reload: reload)
            return true
        } catch APIClientError.offline {
            isOffline = true
            errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
            return false
        } catch {
            if api.isOffline || !networkMonitor.isOnline {
                isOffline = true
                errorMessage = localizedSaveError(error)
                return false
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
            do {
                try await writePlan(payload, reload: reload)
                return true
            } catch APIClientError.offline {
                isOffline = true
                errorMessage = L10n.t("error.offline_write", language: sessionStore.language)
                return false
            } catch {
                isOffline = api.isOffline || !networkMonitor.isOnline
                errorMessage = localizedSaveError(error)
                return false
            }
        }
    }

    private func writePlan(_ payload: [String: Any], reload: Bool) async throws {
        try await api.mutatePlan(payload)
        if reload {
            await loadWeek(silent: true)
        }
    }

    private func localizedLoadError(_ error: Error) -> String {
        if case APIClientError.unauthenticated = error {
            return L10n.t("error.unauthenticated", language: sessionStore.language)
        }
        return L10n.t("error.load_week", language: sessionStore.language)
    }

    private func localizedSaveError(_ error: Error) -> String {
        if case APIClientError.unauthenticated = error {
            return L10n.t("error.unauthenticated", language: sessionStore.language)
        }
        return L10n.t("error.save_failed", language: sessionStore.language)
    }

    private func apply(_ week: WeekResponse) {
        weekPlanId = week.weekPlanId
        weekStart = week.weekStart
        role = week.role
        tasks = week.tasks.map { task in
            let key = Self.taskCompletionKey(id: task.id, date: task.date)
            if let pending = pendingTaskCompletions[key] {
                return task.withCompleted(pending)
            }
            return task
        }
        meals = Self.overlayPendingMealOrder(week.meals, pending: pendingMealOrders)
        notes = week.notes
        if let code = week.householdCode, !code.isEmpty {
            householdCode = code
            sessionStore.updateHouseholdCode(code)
        }
        if selectedDate.isEmpty || !WeekCalendar.datesInWeek(starting: weekStart).contains(selectedDate) {
            selectedDate = WeekCalendar.datesInWeek(starting: weekStart).contains(WeekCalendar.todayString())
                ? WeekCalendar.todayString()
                : weekStart
        }
    }

    private func startNetworkObserver() {
        if networkObserverId == nil {
            networkObserverId = networkMonitor.addObserver { [weak self] online in
                Task { @MainActor in
                    self?.isOffline = !online
                }
            }
        }
        isOffline = api.isOffline || !networkMonitor.isOnline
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

    private func replaceTask(_ task: WeekTask) {
        tasks = tasks.map { existing in
            existing.id == task.id && existing.date == task.date ? task : existing
        }
    }

    private func applyTaskOrder(_ ids: [String]) {
        let lookup = Dictionary(uniqueKeysWithValues: tasks.map { ("\($0.id)|\($0.date)", $0) })
        var next = tasks.filter { $0.date != selectedDate }
        for (index, id) in ids.enumerated() {
            if let task = lookup["\(id)|\(selectedDate)"] {
                next.append(task.withSortOrder(index))
            }
        }
        tasks = next
    }

    private func applyMealOrder(_ ids: [String]) {
        let lookup = Dictionary(uniqueKeysWithValues: meals.map { ($0.id, $0) })
        var next = meals.filter { $0.date != selectedDate }
        for (index, id) in ids.enumerated() {
            if let meal = lookup[id] {
                next.append(meal.withSortOrder(index))
            }
        }
        meals = next
    }

    nonisolated static func taskCompletionKey(id: String, date: String) -> String {
        "\(id)|\(date)"
    }

    nonisolated static func reorderDropIndex(from: Int, dragOffset: CGFloat, itemHeight: CGFloat, itemCount: Int) -> Int {
        guard itemCount > 0 else { return 0 }
        guard itemHeight > 0 else { return min(max(from, 0), itemCount - 1) }
        let delta = Int((dragOffset / itemHeight).rounded())
        return min(max(from + delta, 0), itemCount - 1)
    }

    nonisolated static func reorderDropIndex(from: Int, dragOffset: CGFloat, heights: [CGFloat], spacing: CGFloat) -> Int {
        guard !heights.isEmpty else { return 0 }
        let start = min(max(from, 0), heights.count - 1)
        var target = start
        if dragOffset > 0 {
            var traveled: CGFloat = 0
            var index = start
            while index < heights.count - 1 {
                let step = heights[index + 1] + spacing
                if dragOffset > traveled + step / 2 {
                    target = index + 1
                    traveled += step
                    index += 1
                } else {
                    break
                }
            }
        } else if dragOffset < 0 {
            var traveled: CGFloat = 0
            var index = start
            while index > 0 {
                let step = heights[index - 1] + spacing
                if -dragOffset > traveled + step / 2 {
                    target = index - 1
                    traveled += step
                    index -= 1
                } else {
                    break
                }
            }
        }
        return target
    }

    nonisolated static func overlayPendingMealOrder(_ meals: [WeekMeal], pending: [String: [String]]) -> [WeekMeal] {
        guard !pending.isEmpty else { return meals }
        var next = meals
        for (date, ids) in pending {
            let lookup = Dictionary(uniqueKeysWithValues: next.filter { $0.date == date }.map { ($0.id, $0) })
            let reordered = ids.enumerated().compactMap { index, id in
                lookup[id]?.withSortOrder(index)
            }
            next = next.filter { $0.date != date } + reordered
        }
        return next
    }

    nonisolated static func movedIds(_ ids: [String], moving sourceId: String, onto targetId: String) -> [String]? {
        guard sourceId != targetId,
              let from = ids.firstIndex(of: sourceId),
              let to = ids.firstIndex(of: targetId) else { return nil }
        var next = ids
        let item = next.remove(at: from)
        next.insert(item, at: to)
        return next
    }
}
