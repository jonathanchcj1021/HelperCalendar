import XCTest
@testable import HelperCalendar

final class WeekViewModelTests: XCTestCase {
    func testHelperCannotEditPlan() {
        XCTAssertFalse(WeekViewModel.canEditPlan(role: .helper))
        XCTAssertTrue(WeekViewModel.canEditPlan(role: .employer))
    }

    func testOneSourceDayCopiesOntoEveryTargetDay() {
        XCTAssertEqual(
            WeekViewModel.pairCopyDates(sourceDates: ["2026-12-21"], targetDates: ["2026-12-23", "2026-12-24"]),
            [
                CopyMealPair(source: "2026-12-21", target: "2026-12-23"),
                CopyMealPair(source: "2026-12-21", target: "2026-12-24"),
            ]
        )
    }

    func testCopyPairingRejectsOverlappingDates() {
        XCTAssertNil(WeekViewModel.pairCopyDates(sourceDates: ["2026-12-21"], targetDates: ["2026-12-21"]))
        XCTAssertNil(WeekViewModel.pairCopyDates(sourceDates: ["2026-12-21", "2026-12-22"], targetDates: ["2026-12-24"]))
    }

    func testMealDragUsesMeasuredRowHeight() {
        XCTAssertEqual(WeekViewModel.reorderDropIndex(from: 0, dragOffset: 90, itemHeight: 160, itemCount: 2), 1)
        XCTAssertEqual(WeekViewModel.reorderDropIndex(from: 0, dragOffset: 40, itemHeight: 160, itemCount: 2), 0)
        XCTAssertEqual(WeekViewModel.reorderDropIndex(from: 0, dragOffset: 70, itemHeight: 72, itemCount: 2), 1)
    }

    func testMealDragUsesNeighborHeights() {
        XCTAssertEqual(
            WeekViewModel.reorderDropIndex(from: 0, dragOffset: 40, heights: [140, 140], spacing: 10),
            0
        )
        XCTAssertEqual(
            WeekViewModel.reorderDropIndex(from: 0, dragOffset: 80, heights: [140, 140], spacing: 10),
            1
        )
        XCTAssertEqual(
            WeekViewModel.reorderDropIndex(from: 0, dragOffset: 90, heights: [140, 200], spacing: 10),
            0
        )
        XCTAssertEqual(
            WeekViewModel.reorderDropIndex(from: 0, dragOffset: 110, heights: [140, 200], spacing: 10),
            1
        )
        XCTAssertEqual(
            WeekViewModel.reorderDropIndex(from: 1, dragOffset: -80, heights: [140, 140], spacing: 10),
            0
        )
    }

    func testEditingMealKeepsOriginalSlot() {
        let meal = WeekMeal(
            id: "meal-1",
            date: "2026-12-21",
            slot: .breakfast,
            dishOriginal: "Congee",
            dishZhHant: nil,
            dishEn: nil,
            notesOriginal: "",
            mealTime: nil,
            cooked: false,
            translationFailed: false
        )
        XCTAssertEqual(WeekViewModel.mealSlotForSave(existing: meal, requested: .lunch), .breakfast)
        XCTAssertEqual(WeekViewModel.mealSlotForSave(existing: nil, requested: .dinner), .dinner)
    }

    @MainActor
    func testOnlineLoadFailureDoesNotMarkOfflineOrBlockWrites() async {
        let api = FakeWeekAPI()
        api.isOffline = false
        api.getWeekError = APIClientError.server(code: "HTTP_401", message: "Invalid JWT")
        let cache = FakeWeekCache(week: sampleWeek())
        let monitor = FakeNetworkMonitor(isOnline: true)
        let viewModel = WeekViewModel(api: api, cache: cache, networkMonitor: monitor)

        await viewModel.loadWeek()

        XCTAssertFalse(viewModel.isOffline)
        XCTAssertTrue(viewModel.canWrite)
        XCTAssertEqual(viewModel.errorMessage, L10n.t("error.load_week", language: SessionStore.shared.language))
        XCTAssertNotEqual(viewModel.errorMessage, "Invalid JWT")
        XCTAssertEqual(viewModel.meals.first?.dishOriginal, "Congee")
    }

    @MainActor
    func testOfflineLoadFailureShowsCachedWeekAndBlocksWrites() async {
        let api = FakeWeekAPI()
        api.isOffline = true
        api.getWeekError = APIClientError.offline
        let cache = FakeWeekCache(week: sampleWeek())
        let monitor = FakeNetworkMonitor(isOnline: false)
        let viewModel = WeekViewModel(api: api, cache: cache, networkMonitor: monitor)

        await viewModel.loadWeek()

        XCTAssertTrue(viewModel.isOffline)
        XCTAssertFalse(viewModel.canWrite)
        XCTAssertEqual(viewModel.errorMessage, L10n.t("error.offline_cached", language: SessionStore.shared.language))
        XCTAssertEqual(viewModel.weekPlanId, "plan-1")
    }

    @MainActor
    func testEditingMealUpsertsOriginalSlot() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek()
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        let meal = viewModel.meals[0]

        await viewModel.saveMeal(existing: meal, slot: .dinner, dish: "Noodles", notes: "", mealTime: nil)

        XCTAssertEqual(api.lastPayload?["meal_slot"] as? String, "breakfast")
        XCTAssertEqual(api.lastPayload?["meal_date"] as? String, meal.date)
        XCTAssertEqual(api.lastPayload?["dish_original"] as? String, "Noodles")
        XCTAssertEqual(api.lastPayload?["id"] as? String, meal.id)
    }

    @MainActor
    func testAddingMealInsertsWithoutMealId() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek()
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()

        await viewModel.saveMeal(slot: .dinner, dish: "Fish", notes: "", mealTime: nil)

        XCTAssertEqual(api.lastPayload?["meal_slot"] as? String, "dinner")
        XCTAssertNil(api.lastPayload?["id"])
    }

    @MainActor
    func testWeekErrorsUseChosenLanguage() async {
        let originalLanguage = SessionStore.shared.language
        defer { SessionStore.shared.language = originalLanguage }

        let api = FakeWeekAPI()
        api.getWeekError = APIClientError.server(code: "HTTP_500", message: "Unable to load week")
        api.mutateError = APIClientError.server(code: "WRITE_FAILED", message: "Unable to save meal")
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: nil),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )

        SessionStore.shared.language = .zhHant
        await viewModel.loadWeek()
        XCTAssertEqual(viewModel.errorMessage, "未能載入本週計劃。")
        XCTAssertNotEqual(viewModel.errorMessage, "Unable to load week")

        api.getWeekError = nil
        api.week = sampleWeek()
        await viewModel.loadWeek()
        await viewModel.saveMeal(slot: .lunch, dish: "Rice", notes: "", mealTime: nil)
        XCTAssertEqual(viewModel.errorMessage, "未能儲存，請再試。")
        XCTAssertNotEqual(viewModel.errorMessage, "Unable to save meal")

        SessionStore.shared.language = .en
        await viewModel.loadWeek()
        api.getWeekError = APIClientError.decoding
        await viewModel.loadWeek()
        XCTAssertEqual(viewModel.errorMessage, "Unable to load this week.")
    }

    @MainActor
    func testOnlineWriteRetriesOnceThenSucceeds() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek()
        api.mutateFailuresRemaining = 1
        api.mutateError = APIClientError.server(code: "WRITE_FAILED", message: "Unable to save meal")
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()

        let addedNote = await viewModel.addNote("Need fish")
        XCTAssertTrue(addedNote)
        XCTAssertEqual(api.mutateCallCount, 2)
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testOfflineWriteDoesNotRetry() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek()
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        api.mutateError = APIClientError.offline

        let addedNote = await viewModel.addNote("Need fish")
        XCTAssertFalse(addedNote)
        XCTAssertEqual(api.mutateCallCount, 1)
        XCTAssertEqual(viewModel.errorMessage, L10n.t("error.offline_write", language: SessionStore.shared.language))
    }

    @MainActor
    func testFailedWritesReturnFalseAndShowLocalizedError() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek()
        api.mutateError = APIClientError.server(code: "WRITE_FAILED", message: "Unable to save meal")
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()

        let savedTask = await viewModel.saveTask(
            id: nil,
            text: "Sweep",
            repeatsWeekly: false,
            repeatDays: Array(repeating: false, count: 7)
        )
        XCTAssertFalse(savedTask)

        let savedMeal = await viewModel.saveMeal(slot: .lunch, dish: "Rice", notes: "", mealTime: nil)
        XCTAssertFalse(savedMeal)

        let addedNote = await viewModel.addNote("Need fish")
        XCTAssertFalse(addedNote)
        XCTAssertEqual(viewModel.errorMessage, L10n.t("error.save_failed", language: SessionStore.shared.language))
        XCTAssertNotEqual(viewModel.errorMessage, "Unable to save meal")
    }

    @MainActor
    func testToggleTaskUpdatesCompletedBeforeBackendReturns() async {
        let api = FakeWeekAPI()
        api.week = sampleWeekWithTask()
        api.mutateDelayNanoseconds = 250_000_000
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeekWithTask()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        viewModel.selectDate("2026-12-21")
        XCTAssertEqual(viewModel.selectedTasks.first?.completed, false)

        let toggle = Task { await viewModel.toggleTask(viewModel.selectedTasks[0]) }
        try? await Task.sleep(nanoseconds: 40_000_000)
        XCTAssertEqual(viewModel.selectedTasks.first?.completed, true)
        await toggle.value
        XCTAssertEqual(viewModel.selectedTasks.first?.completed, true)
    }

    @MainActor
    func testSilentReloadDoesNotRevertInFlightToggle() async {
        let api = FakeWeekAPI()
        api.week = sampleWeekWithTask()
        api.mutateDelayNanoseconds = 250_000_000
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeekWithTask()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        viewModel.selectDate("2026-12-21")

        let toggle = Task { await viewModel.toggleTask(viewModel.selectedTasks[0]) }
        try? await Task.sleep(nanoseconds: 40_000_000)
        await viewModel.loadWeek(silent: true)
        XCTAssertEqual(viewModel.selectedTasks.first?.completed, true)
        await toggle.value
        XCTAssertEqual(viewModel.selectedTasks.first?.completed, true)
    }

    @MainActor
    func testSelectedMealsFollowSortOrder() async {
        let api = FakeWeekAPI()
        api.week = sampleWeekWithOrderedMeals()
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeekWithOrderedMeals()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        viewModel.selectDate("2026-12-21")
        XCTAssertEqual(viewModel.selectedMeals.map(\.id), ["meal-dinner", "meal-breakfast"])
    }

    @MainActor
    func testEmployerReorderTasksSendsOrderedIds() async {
        let api = FakeWeekAPI()
        api.week = sampleWeekWithTwoTasks()
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeekWithTwoTasks()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        viewModel.selectDate("2026-12-21")

        let moved = await viewModel.reorderTasks(moving: "task-2", onto: "task-1")
        XCTAssertTrue(moved)
        XCTAssertEqual(api.lastPayload?["action"] as? String, "reorder_tasks")
        XCTAssertEqual(api.lastPayload?["date"] as? String, "2026-12-21")
        XCTAssertEqual(api.lastPayload?["task_ids"] as? [String], ["task-2", "task-1"])
        XCTAssertEqual(viewModel.selectedTasks.map(\.id), ["task-2", "task-1"])
    }

    @MainActor
    func testEmployerReorderMealsKeepsOrderAfterReload() async {
        let api = FakeWeekAPI()
        api.week = sampleWeekWithOrderedMeals()
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeekWithOrderedMeals()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        viewModel.selectDate("2026-12-21")
        XCTAssertEqual(viewModel.selectedMeals.map(\.id), ["meal-dinner", "meal-breakfast"])

        let moved = await viewModel.reorderMeals(moving: "meal-breakfast", onto: "meal-dinner")
        XCTAssertTrue(moved)
        XCTAssertEqual(api.lastPayload?["action"] as? String, "reorder_meals")
        XCTAssertEqual(api.lastPayload?["date"] as? String, "2026-12-21")
        XCTAssertEqual(api.lastPayload?["meal_ids"] as? [String], ["meal-breakfast", "meal-dinner"])
        XCTAssertEqual(viewModel.selectedMeals.map(\.id), ["meal-breakfast", "meal-dinner"])
    }

    @MainActor
    func testSilentReloadDoesNotRevertInFlightMealReorder() async {
        let api = FakeWeekAPI()
        api.week = sampleWeekWithOrderedMeals()
        api.mutateDelayNanoseconds = 250_000_000
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeekWithOrderedMeals()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        viewModel.selectDate("2026-12-21")

        let reorder = Task { await viewModel.reorderMeals(moving: "meal-breakfast", onto: "meal-dinner") }
        try? await Task.sleep(nanoseconds: 40_000_000)
        await viewModel.loadWeek(silent: true)
        XCTAssertEqual(viewModel.selectedMeals.map(\.id), ["meal-breakfast", "meal-dinner"])
        let moved = await reorder.value
        XCTAssertTrue(moved)
        XCTAssertEqual(viewModel.selectedMeals.map(\.id), ["meal-breakfast", "meal-dinner"])
    }

    @MainActor
    func testEmployerCopyMealsSendsCopyPayload() async {
        let api = FakeWeekAPI()
        api.week = sampleWeekWithOrderedMeals()
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeekWithOrderedMeals()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()

        let copied = await viewModel.copyMeals(
            sourceDates: ["2026-12-21"],
            targetDates: ["2026-12-23", "2026-12-24"]
        )
        XCTAssertTrue(copied)
        XCTAssertEqual(api.lastPayload?["action"] as? String, "copy_meals")
        XCTAssertEqual(api.lastPayload?["week_plan_id"] as? String, "plan-1")
        XCTAssertEqual(api.lastPayload?["source_dates"] as? [String], ["2026-12-21"])
        XCTAssertEqual(api.lastPayload?["target_dates"] as? [String], ["2026-12-23", "2026-12-24"])
        XCTAssertEqual(api.lastPayload?["replace_existing"] as? Bool, true)
    }

    @MainActor
    func testHelperCannotCopyMeals() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek(role: .helper)
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek(role: .helper)),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()

        let copied = await viewModel.copyMeals(sourceDates: ["2026-12-21"], targetDates: ["2026-12-23"])
        XCTAssertFalse(copied)
        XCTAssertNil(api.lastPayload)
    }

    @MainActor
    func testHelperCannotReorderTasks() async {
        let api = FakeWeekAPI()
        api.week = sampleWeekWithTwoTasks(role: .helper)
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeekWithTwoTasks(role: .helper)),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        viewModel.selectDate("2026-12-21")

        let moved = await viewModel.reorderTasks(moving: "task-2", onto: "task-1")
        XCTAssertFalse(moved)
        XCTAssertNil(api.lastPayload)
    }

    @MainActor
    func testFailedToggleTaskRestoresPreviousCompletedState() async {
        let api = FakeWeekAPI()
        api.week = sampleWeekWithTask()
        api.mutateError = APIClientError.server(code: "WRITE_FAILED", message: "Unable to toggle task")
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeekWithTask()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()
        viewModel.selectDate("2026-12-21")

        await viewModel.toggleTask(viewModel.selectedTasks[0])
        XCTAssertEqual(viewModel.selectedTasks.first?.completed, false)
        XCTAssertEqual(viewModel.errorMessage, L10n.t("error.save_failed", language: SessionStore.shared.language))
    }

    @MainActor
    func testSuccessfulNoteWriteReturnsTrue() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek()
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()

        let addedNote = await viewModel.addNote("Need fish")
        XCTAssertTrue(addedNote)
        XCTAssertEqual(api.lastPayload?["action"] as? String, "add_note")
    }

    @MainActor
    func testEmployerDeleteMealSendsDeleteMealAction() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek()
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek()),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()

        let deleted = await viewModel.deleteMeal(viewModel.meals[0])
        XCTAssertTrue(deleted)
        XCTAssertEqual(api.lastPayload?["action"] as? String, "delete_meal")
        XCTAssertEqual(api.lastPayload?["meal_id"] as? String, "meal-1")
    }

    @MainActor
    func testHelperCannotDeleteMeal() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek(role: .helper)
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek(role: .helper)),
            networkMonitor: FakeNetworkMonitor(isOnline: true)
        )
        await viewModel.loadWeek()

        let deleted = await viewModel.deleteMeal(viewModel.meals[0])
        XCTAssertFalse(deleted)
        XCTAssertNil(api.lastPayload)
    }

    @MainActor
    func testNetworkMonitorIsOnlineReadableOnMainActor() {
        let online = NetworkMonitor.shared.isOnline
        XCTAssertEqual(online, NetworkMonitor.shared.isOnline)
    }

    @MainActor
    func testNetworkObserverIsRestoredAfterVisibleSessionRestart() async {
        let api = FakeWeekAPI()
        api.week = sampleWeek()
        api.isOffline = false
        let monitor = FakeNetworkMonitor(isOnline: true)
        let viewModel = WeekViewModel(
            api: api,
            cache: FakeWeekCache(week: sampleWeek()),
            networkMonitor: monitor
        )

        XCTAssertEqual(monitor.observerCount, 1)
        XCTAssertFalse(viewModel.isOffline)

        viewModel.stopVisibleSession()
        XCTAssertEqual(monitor.observerCount, 0)

        monitor.setOnline(false)
        await Task.yield()
        XCTAssertFalse(viewModel.isOffline)

        await viewModel.startVisibleSession()
        XCTAssertEqual(monitor.observerCount, 1)
        XCTAssertTrue(viewModel.isOffline)

        monitor.setOnline(true)
        await waitForOffline(viewModel, expected: false)
        XCTAssertTrue(viewModel.canWrite)

        monitor.setOnline(false)
        await waitForOffline(viewModel, expected: true)
        XCTAssertFalse(viewModel.canWrite)
    }

    func testFailedTranslationNoteKeepsUntranslatedFlag() {
        let note = WeekNote(
            id: "note-1",
            noteDate: "2026-12-21",
            taskId: nil,
            mealId: nil,
            originalText: "No fish today",
            textZhHant: nil,
            textEn: nil,
            translationFailed: true
        )
        XCTAssertTrue(note.translationFailed)
        XCTAssertEqual(note.displayText(language: .en), "No fish today")
    }
}

private func sampleWeekWithTask(role: UserRole = .employer) -> WeekResponse {
    WeekResponse(
        weekPlanId: "plan-1",
        weekStart: "2026-12-21",
        role: role,
        tasks: [
            WeekTask(
                id: "task-1",
                date: "2026-12-21",
                originalText: "Sweep",
                textZhHant: nil,
                textEn: nil,
                translationFailed: false,
                completed: false
            ),
        ],
        meals: [],
        notes: []
    )
}

private func sampleWeekWithTwoTasks(role: UserRole = .employer) -> WeekResponse {
    WeekResponse(
        weekPlanId: "plan-1",
        weekStart: "2026-12-21",
        role: role,
        tasks: [
            WeekTask(
                id: "task-1",
                date: "2026-12-21",
                originalText: "Sweep",
                textZhHant: nil,
                textEn: nil,
                translationFailed: false,
                completed: false,
                sortOrder: 0
            ),
            WeekTask(
                id: "task-2",
                date: "2026-12-21",
                originalText: "Mop",
                textZhHant: nil,
                textEn: nil,
                translationFailed: false,
                completed: false,
                sortOrder: 1
            ),
        ],
        meals: [],
        notes: []
    )
}

private func sampleWeekWithOrderedMeals() -> WeekResponse {
    WeekResponse(
        weekPlanId: "plan-1",
        weekStart: "2026-12-21",
        role: .employer,
        tasks: [],
        meals: [
            WeekMeal(
                id: "meal-breakfast",
                date: "2026-12-21",
                slot: .breakfast,
                dishOriginal: "Congee",
                dishZhHant: nil,
                dishEn: nil,
                notesOriginal: "",
                mealTime: nil,
                cooked: false,
                translationFailed: false,
                sortOrder: 1
            ),
            WeekMeal(
                id: "meal-dinner",
                date: "2026-12-21",
                slot: .dinner,
                dishOriginal: "Fish",
                dishZhHant: nil,
                dishEn: nil,
                notesOriginal: "",
                mealTime: nil,
                cooked: false,
                translationFailed: false,
                sortOrder: 0
            ),
        ],
        notes: []
    )
}

private func sampleWeek(role: UserRole = .employer) -> WeekResponse {
    WeekResponse(
        weekPlanId: "plan-1",
        weekStart: "2026-12-21",
        role: role,
        tasks: [],
        meals: [
            WeekMeal(
                id: "meal-1",
                date: "2026-12-21",
                slot: .breakfast,
                dishOriginal: "Congee",
                dishZhHant: nil,
                dishEn: nil,
                notesOriginal: "",
                mealTime: nil,
                cooked: false,
                translationFailed: false
            ),
        ],
        notes: []
    )
}

@MainActor
private final class FakeWeekAPI: WeekAPIClient {
    var isOffline = false
    var week: WeekResponse?
    var getWeekError: Error?
    var mutateError: Error?
    var lastPayload: [String: Any]?
    var mutateCallCount = 0
    var mutateFailuresRemaining: Int?
    var mutateDelayNanoseconds: UInt64 = 0

    func getWeek(weekStart: String?) async throws -> WeekResponse {
        if let getWeekError { throw getWeekError }
        if let week { return week }
        throw APIClientError.server(code: "HTTP_500", message: "Request failed")
    }

    func mutatePlan(_ payload: [String: Any]) async throws {
        mutateCallCount += 1
        lastPayload = payload
        if mutateDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: mutateDelayNanoseconds)
        }
        if let remaining = mutateFailuresRemaining {
            if remaining > 0 {
                mutateFailuresRemaining = remaining - 1
                throw mutateError ?? APIClientError.server(code: "WRITE_FAILED", message: "Unable to save")
            }
            return
        }
        if let mutateError { throw mutateError }
        applyMutation(payload)
    }

    private func applyMutation(_ payload: [String: Any]) {
        guard var current = week else { return }
        if payload["action"] as? String == "toggle_task",
           let taskId = payload["task_id"] as? String,
           let date = payload["date"] as? String,
           let completed = payload["completed"] as? Bool {
            current = WeekResponse(
                weekPlanId: current.weekPlanId,
                weekStart: current.weekStart,
                role: current.role,
                householdCode: current.householdCode,
                tasks: current.tasks.map { task in
                    guard task.id == taskId, task.date == date else { return task }
                    return task.withCompleted(completed)
                },
                meals: current.meals,
                notes: current.notes
            )
            week = current
        }
        if payload["action"] as? String == "reorder_meals",
           let ids = payload["meal_ids"] as? [String] {
            let lookup = Dictionary(uniqueKeysWithValues: current.meals.map { ($0.id, $0) })
            current = WeekResponse(
                weekPlanId: current.weekPlanId,
                weekStart: current.weekStart,
                role: current.role,
                householdCode: current.householdCode,
                tasks: current.tasks,
                meals: ids.enumerated().compactMap { index, id in
                    lookup[id]?.withSortOrder(index)
                } + current.meals.filter { !ids.contains($0.id) },
                notes: current.notes
            )
            week = current
        }
        if payload["action"] as? String == "reorder_tasks",
           let ids = payload["task_ids"] as? [String] {
            let lookup = Dictionary(uniqueKeysWithValues: current.tasks.map { ($0.id, $0) })
            current = WeekResponse(
                weekPlanId: current.weekPlanId,
                weekStart: current.weekStart,
                role: current.role,
                householdCode: current.householdCode,
                tasks: ids.enumerated().compactMap { index, id in
                    lookup[id]?.withSortOrder(index)
                } + current.tasks.filter { !ids.contains($0.id) },
                meals: current.meals,
                notes: current.notes
            )
            week = current
        }
    }

    func subscribeToPlanChanges(onChange: @escaping () -> Void) {}

    func unsubscribeFromPlanChanges() {}
}

private final class FakeWeekCache: WeekCaching {
    var week: WeekResponse?

    init(week: WeekResponse?) {
        self.week = week
    }

    func loadWeek() -> WeekResponse? {
        week
    }
}

private final class FakeNetworkMonitor: ConnectivityMonitoring {
    var isOnline: Bool
    private var observers: [UUID: (Bool) -> Void] = [:]

    var observerCount: Int { observers.count }

    init(isOnline: Bool) {
        self.isOnline = isOnline
    }

    func addObserver(_ handler: @escaping (Bool) -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        return id
    }

    func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    func setOnline(_ online: Bool) {
        isOnline = online
        observers.values.forEach { $0(online) }
    }
}

@MainActor
private func waitForOffline(_ viewModel: WeekViewModel, expected: Bool, file: StaticString = #filePath, line: UInt = #line) async {
    for _ in 0..<50 {
        if viewModel.isOffline == expected { return }
        await Task.yield()
    }
    XCTAssertEqual(viewModel.isOffline, expected, file: file, line: line)
}
