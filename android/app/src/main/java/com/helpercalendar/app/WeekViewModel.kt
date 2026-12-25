package com.helpercalendar.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.util.UUID

enum class UserRole { EMPLOYER, HELPER }

class WeekViewModel @JvmOverloads constructor(
    private val api: WeekApiClient = AppServices.api,
    private val sessionStore: SessionStore = AppServices.sessionStore,
    private val cache: WeekCaching = AppServices.weekCache,
    private val networkMonitor: ConnectivityMonitoring = AppServices.networkMonitor,
) : ViewModel() {
    private val _offline = MutableStateFlow(false)
    val offline: StateFlow<Boolean> = _offline.asStateFlow()

    private val _weekStart = MutableStateFlow(WeekCalendar.mondayStart())
    val weekStart: StateFlow<String> = _weekStart.asStateFlow()

    private val _selectedDate = MutableStateFlow(WeekCalendar.todayString())
    val selectedDate: StateFlow<String> = _selectedDate.asStateFlow()

    private val _tasks = MutableStateFlow<List<WeekTask>>(emptyList())
    val tasks: StateFlow<List<WeekTask>> = _tasks.asStateFlow()

    private val _meals = MutableStateFlow<List<WeekMeal>>(emptyList())
    val meals: StateFlow<List<WeekMeal>> = _meals.asStateFlow()

    private val _notes = MutableStateFlow<List<WeekNote>>(emptyList())
    val notes: StateFlow<List<WeekNote>> = _notes.asStateFlow()

    private val _weekPlanId = MutableStateFlow("")
    val weekPlanId: StateFlow<String> = _weekPlanId.asStateFlow()

    private val _role = MutableStateFlow(sessionStore.session.value?.role ?: UserRole.EMPLOYER)
    val role: StateFlow<UserRole> = _role.asStateFlow()

    private val _errorMessage = MutableStateFlow<String?>(null)
    val errorMessage: StateFlow<String?> = _errorMessage.asStateFlow()

    private val _isLoading = MutableStateFlow(false)
    val isLoading: StateFlow<Boolean> = _isLoading.asStateFlow()

    private val _isSaving = MutableStateFlow(false)
    val isSaving: StateFlow<Boolean> = _isSaving.asStateFlow()

    private val _householdCode = MutableStateFlow(sessionStore.session.value?.householdCode ?: "")
    val householdCode: StateFlow<String> = _householdCode.asStateFlow()

    private var pollJob: Job? = null
    private var networkObserverId: UUID? = null
    private val pendingTaskCompletions = mutableMapOf<String, Boolean>()
    private val pendingMealOrders = mutableMapOf<String, List<String>>()

    val canEditPlan: Boolean
        get() = canEditPlan(_role.value)

    val canWrite: Boolean
        get() = !_offline.value

    val weekDates: List<String>
        get() = WeekCalendar.datesInWeek(_weekStart.value)

    val selectedTasks: List<WeekTask>
        get() = _tasks.value.filter { it.date == _selectedDate.value }.sortedForDay()

    val selectedMeals: List<WeekMeal>
        get() = _meals.value.filter { it.date == _selectedDate.value }.sortedForDay()

    fun mealsOn(date: String): List<WeekMeal> =
        _meals.value.filter { it.date == date }.sortedForDay()

    val selectedNotes: List<WeekNote>
        get() = _notes.value.filter { it.noteDate == _selectedDate.value }

    init {
        if (!weekDates.contains(_selectedDate.value)) {
            _selectedDate.value = _weekStart.value
        }
        startNetworkObserver()
    }

    fun startVisibleSession() {
        _role.value = sessionStore.session.value?.role ?: _role.value
        startNetworkObserver()
        viewModelScope.launch { loadWeek() }
        api.subscribeToPlanChanges {
            viewModelScope.launch { loadWeek(silent = true) }
        }
        startPolling()
    }

    fun stopVisibleSession() {
        pollJob?.cancel()
        pollJob = null
        api.unsubscribeFromPlanChanges()
        networkObserverId?.let { networkMonitor.removeObserver(it) }
        networkObserverId = null
    }

    suspend fun loadWeek(silent: Boolean = false) {
        if (!silent) _isLoading.value = true
        try {
            _offline.value = api.isOffline || !networkMonitor.isOnline
            val week = withContext(Dispatchers.IO) {
                api.getWeek(_weekStart.value.ifEmpty { null })
            }
            apply(week)
            _errorMessage.value = if (_offline.value) {
                sessionStore.t("error_offline_cached")
            } else {
                null
            }
        } catch (error: Exception) {
            _offline.value = api.isOffline || !networkMonitor.isOnline
            if (_offline.value) {
                val cached = cache.loadWeek()
                if (cached != null) {
                    apply(cached)
                    _errorMessage.value = sessionStore.t("error_offline_cached")
                } else {
                    _errorMessage.value = sessionStore.t("error_offline")
                }
            } else {
                cache.loadWeek()?.let { apply(it) }
                _errorMessage.value = localizedLoadError(error)
            }
        } finally {
            if (!silent) _isLoading.value = false
        }
    }

    fun selectDate(date: String) {
        _selectedDate.value = date
    }

    fun toggleTask(task: WeekTask) {
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return
        }
        val current = _tasks.value.firstOrNull { it.id == task.id && it.date == task.date } ?: return
        val nextCompleted = !current.completed
        val key = taskCompletionKey(current.id, current.date)
        pendingTaskCompletions[key] = nextCompleted
        _tasks.value = _tasks.value.withCompleted(current.id, current.date, nextCompleted)
        viewModelScope.launch {
            val saved = mutate(
                buildJsonObject {
                    put("action", "toggle_task")
                    put("task_id", current.id)
                    put("date", current.date)
                    put("completed", nextCompleted)
                },
                blocksUi = false,
            )
            pendingTaskCompletions.remove(key)
            if (!saved) {
                _tasks.value = _tasks.value.withCompleted(current.id, current.date, current.completed)
            }
        }
    }

    fun reorderTasks(moving: String, onto: String) {
        if (!canEditPlan) return
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return
        }
        val nextIds = movedIds(selectedTasks.map { it.id }, moving, onto) ?: return
        _tasks.value = _tasks.value.withDayOrder(_selectedDate.value, nextIds)
        viewModelScope.launch {
            val saved = mutate(
                buildJsonObject {
                    put("action", "reorder_tasks")
                    put("date", _selectedDate.value)
                    put("task_ids", JsonArray(nextIds.map { JsonPrimitive(it) }))
                },
                reload = false,
            )
            if (!saved) loadWeek(silent = true)
        }
    }

    fun reorderMeals(moving: String, onto: String) {
        if (!canEditPlan) return
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return
        }
        val nextIds = movedIds(selectedMeals.map { it.id }, moving, onto) ?: return
        pendingMealOrders[_selectedDate.value] = nextIds
        _meals.value = _meals.value.withDayOrder(_selectedDate.value, nextIds)
        viewModelScope.launch {
            val saved = mutate(
                buildJsonObject {
                    put("action", "reorder_meals")
                    put("date", _selectedDate.value)
                    put("meal_ids", JsonArray(nextIds.map { JsonPrimitive(it) }))
                },
                reload = false,
            )
            pendingMealOrders.remove(_selectedDate.value)
            if (!saved) loadWeek(silent = true)
        }
    }

    fun toggleMeal(meal: WeekMeal) {
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return
        }
        viewModelScope.launch {
            mutate(
                buildJsonObject {
                    put("action", "toggle_meal")
                    put("meal_id", meal.id)
                    put("cooked", !meal.cooked)
                },
            )
        }
    }

    suspend fun addNote(text: String): Boolean {
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return false
        }
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return false
        return mutate(
            buildJsonObject {
                put("action", "add_note")
                put("note_date", _selectedDate.value)
                put("original_text", trimmed)
            },
        )
    }

    suspend fun saveTask(
        id: String?,
        text: String,
        repeatsWeekly: Boolean,
        repeatDays: List<Boolean>,
    ): Boolean {
        if (!canEditPlan) return false
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return false
        }
        return mutate(
            buildJsonObject {
                put("action", "upsert_task")
                put("original_text", text)
                put("repeats_weekly", repeatsWeekly)
                put("repeat_days", JsonArray(repeatDays.map { JsonPrimitive(it) }))
                put("task_date", _selectedDate.value)
                if (id != null) put("id", id)
            },
        )
    }

    suspend fun deleteTask(task: WeekTask): Boolean {
        if (!canEditPlan) return false
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return false
        }
        return mutate(
            buildJsonObject {
                put("action", "delete_task")
                put("task_id", task.id)
            },
        )
    }

    suspend fun saveMeal(
        existing: WeekMeal? = null,
        slot: MealSlot,
        dish: String,
        notes: String,
        mealTime: String?,
    ): Boolean {
        if (!canEditPlan) return false
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return false
        }
        val resolvedSlot = mealSlotForSave(existing, slot)
        val mealDate = existing?.date ?: _selectedDate.value
        return mutate(
            buildJsonObject {
                put("action", "upsert_meal")
                put("week_plan_id", _weekPlanId.value)
                put("meal_date", mealDate)
                put("meal_slot", resolvedSlot.wire)
                put("dish_original", dish)
                put("notes_original", notes)
                if (!mealTime.isNullOrBlank()) put("meal_time", mealTime)
                if (existing != null) put("id", existing.id)
            },
        )
    }

    suspend fun copyMeals(sourceDates: List<String>, targetDates: List<String>): Boolean {
        if (!canEditPlan) return false
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return false
        }
        if (pairCopyDates(sourceDates, targetDates) == null) return false
        return mutate(
            buildJsonObject {
                put("action", "copy_meals")
                put("week_plan_id", _weekPlanId.value)
                put("source_dates", JsonArray(sourceDates.distinct().sorted().map { JsonPrimitive(it) }))
                put("target_dates", JsonArray(targetDates.distinct().sorted().map { JsonPrimitive(it) }))
                put("replace_existing", true)
            },
        )
    }

    suspend fun deleteMeal(meal: WeekMeal): Boolean {
        if (!canEditPlan) return false
        if (!canWrite) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return false
        }
        return mutate(
            buildJsonObject {
                put("action", "delete_meal")
                put("meal_id", meal.id)
            },
        )
    }

    private suspend fun mutate(payload: JsonObject, blocksUi: Boolean = true, reload: Boolean = true): Boolean {
        if (blocksUi) _isSaving.value = true
        return try {
            writePlan(payload, reload)
            true
        } catch (_: ApiClientError.Offline) {
            _offline.value = true
            _errorMessage.value = sessionStore.t("error_offline_write")
            false
        } catch (error: Exception) {
            if (api.isOffline || !networkMonitor.isOnline) {
                _offline.value = true
                _errorMessage.value = localizedSaveError(error)
                return false
            }
            delay(400)
            try {
                writePlan(payload, reload)
                true
            } catch (_: ApiClientError.Offline) {
                _offline.value = true
                _errorMessage.value = sessionStore.t("error_offline_write")
                false
            } catch (retryError: Exception) {
                _offline.value = api.isOffline || !networkMonitor.isOnline
                _errorMessage.value = localizedSaveError(retryError)
                false
            }
        } finally {
            if (blocksUi) _isSaving.value = false
        }
    }

    private suspend fun writePlan(payload: JsonObject, reload: Boolean) {
        withContext(Dispatchers.IO) { api.mutatePlan(payload) }
        if (reload) loadWeek(silent = true)
    }

    private fun localizedLoadError(error: Exception): String {
        return if (error is ApiClientError.Unauthenticated) {
            sessionStore.t("error_unauthenticated")
        } else {
            sessionStore.t("error_load_week")
        }
    }

    private fun localizedSaveError(error: Exception): String {
        return if (error is ApiClientError.Unauthenticated) {
            sessionStore.t("error_unauthenticated")
        } else {
            sessionStore.t("error_save_failed")
        }
    }

    private fun apply(week: WeekResponse) {
        _weekPlanId.value = week.weekPlanId
        _weekStart.value = week.weekStart
        _role.value = week.userRole
        _tasks.value = week.tasks.overlayPending(pendingTaskCompletions)
        _meals.value = week.meals.overlayPendingMealOrder(pendingMealOrders)
        _notes.value = week.notes
        week.householdCode?.takeIf { it.isNotBlank() }?.let { code ->
            _householdCode.value = code
            sessionStore.updateHouseholdCode(code)
        }
        val dates = WeekCalendar.datesInWeek(week.weekStart)
        if (_selectedDate.value.isEmpty() || !dates.contains(_selectedDate.value)) {
            _selectedDate.value = if (dates.contains(WeekCalendar.todayString())) {
                WeekCalendar.todayString()
            } else {
                week.weekStart
            }
        }
    }

    private fun startNetworkObserver() {
        if (networkObserverId == null) {
            networkObserverId = networkMonitor.addObserver { online ->
                _offline.value = !online
            }
        }
        _offline.value = api.isOffline || !networkMonitor.isOnline
    }

    private fun startPolling() {
        pollJob?.cancel()
        pollJob = viewModelScope.launch {
            while (isActive) {
                delay(4_000)
                loadWeek(silent = true)
            }
        }
    }

    companion object {
        fun canEditPlan(role: UserRole): Boolean = role == UserRole.EMPLOYER

        fun mealSlotForSave(existing: WeekMeal?, requested: MealSlot): MealSlot =
            existing?.slot ?: requested
    }
}
