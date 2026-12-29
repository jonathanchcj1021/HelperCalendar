package com.helpercalendar.app.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.DragHandle
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import kotlin.math.roundToInt
import androidx.lifecycle.viewmodel.compose.viewModel
import com.helpercalendar.app.AppLanguage
import com.helpercalendar.app.AppServices
import com.helpercalendar.app.MealSlot
import com.helpercalendar.app.UserRole
import com.helpercalendar.app.WeekCalendar
import com.helpercalendar.app.WeekMeal
import com.helpercalendar.app.WeekTask
import com.helpercalendar.app.WeekViewModel
import com.helpercalendar.app.displayDish
import com.helpercalendar.app.displayNotes
import com.helpercalendar.app.displayText
import com.helpercalendar.app.reorderDropIndex
import com.helpercalendar.app.sortedForDay
import com.helpercalendar.app.ui.theme.AppTheme
import kotlinx.coroutines.launch

@Composable
fun WeekScreen(
    modifier: Modifier = Modifier,
    language: AppLanguage,
    viewModel: WeekViewModel = viewModel(),
) {
    val t = { key: String -> AppServices.sessionStore.t(key) }
    val offline by viewModel.offline.collectAsState()
    val weekStart by viewModel.weekStart.collectAsState()
    val selectedDate by viewModel.selectedDate.collectAsState()
    val tasks by viewModel.tasks.collectAsState()
    val meals by viewModel.meals.collectAsState()
    val notes by viewModel.notes.collectAsState()
    val role by viewModel.role.collectAsState()
    val error by viewModel.errorMessage.collectAsState()
    val saving by viewModel.isSaving.collectAsState()
    val canEdit = WeekViewModel.canEditPlan(role)
    val canWrite = !offline
    val canSave = canWrite && !saving
    val haptic = LocalHapticFeedback.current
    val weekDates = WeekCalendar.datesInWeek(weekStart)
    val selectedTasks = tasks.filter { it.date == selectedDate }.sortedForDay()
    val selectedMeals = meals.filter { it.date == selectedDate }.sortedForDay()
    val selectedNotes = notes.filter { it.noteDate == selectedDate }
    var noteText by remember { mutableStateOf("") }
    var showAddTask by remember { mutableStateOf(false) }
    var showAddMeal by remember { mutableStateOf(false) }
    var showMealsOverview by remember { mutableStateOf(false) }
    var editingTask by remember { mutableStateOf<WeekTask?>(null) }
    var editingMeal by remember { mutableStateOf<WeekMeal?>(null) }
    var reordering by remember { mutableStateOf(false) }
    var mealDragFrom by remember { mutableStateOf<Int?>(null) }
    var mealDragOffset by remember { mutableFloatStateOf(0f) }
    val mealRowHeights = remember { mutableStateListOf<Float>() }
    var taskDragFrom by remember { mutableStateOf<Int?>(null) }
    var taskDragOffset by remember { mutableFloatStateOf(0f) }
    val taskRowHeights = remember { mutableStateListOf<Float>() }
    val mealSpacingPx = with(LocalDensity.current) { 16.dp.toPx() }
    val scope = rememberCoroutineScope()

    DisposableEffect(Unit) {
        viewModel.startVisibleSession()
        onDispose { viewModel.stopVisibleSession() }
    }

    Column(modifier = modifier.fillMaxSize().background(AppTheme.background)) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(AppTheme.header)
                .padding(20.dp),
        ) {
            Text(
                if (role == UserRole.HELPER) t("role_helper") else t("role_family"),
                style = AppTheme.caption.copy(color = Color.White.copy(alpha = 0.8f)),
            )
            Text(t("week_title"), style = AppTheme.title)
        }
        if (offline) {
            Text(
                t("error_offline_cached"),
                style = AppTheme.caption.copy(color = AppTheme.warning),
                modifier = Modifier
                    .fillMaxWidth()
                    .background(AppTheme.warningBackground)
                    .padding(12.dp),
            )
        }
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            weekDates.forEachIndexed { index, date ->
                val selected = selectedDate == date
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .background(if (selected) AppTheme.header else AppTheme.dayIdle, RoundedCornerShape(10.dp))
                        .clickable { viewModel.selectDate(date) }
                        .padding(vertical = 10.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(weekdayLabel(index, t), style = AppTheme.caption.copy(color = if (selected) Color.White else AppTheme.text))
                    Text(date.takeLast(2), style = AppTheme.body.copy(color = if (selected) Color.White else AppTheme.text))
                }
            }
        }
        Column(
            modifier = Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState(), enabled = !reordering)
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(t("week_meals"), style = AppTheme.heading.copy(color = AppTheme.accent), modifier = Modifier.weight(1f))
                TextButton(onClick = { showMealsOverview = true }) {
                    Text(t("week_overview"), style = AppTheme.caption.copy(color = AppTheme.accent))
                }
                if (canEdit) {
                    PlusCircleButton(
                        contentDescription = t("week_add_meal"),
                        enabled = canSave,
                        onClick = { showAddMeal = true },
                    )
                }
            }
            if (selectedMeals.isEmpty()) {
                EmptyDayCard(
                    message = t("week_no_meals"),
                    actionLabel = if (canEdit) t("week_add_first_meal") else null,
                    enabled = canSave,
                    onAction = { showAddMeal = true },
                )
            }
            selectedMeals.forEachIndexed { index, meal ->
                ReorderableRow(
                    enabled = canEdit && canWrite,
                    itemCount = selectedMeals.size,
                    index = index,
                    draggingIndex = mealDragFrom,
                    dragOffsetPx = mealDragOffset,
                    heightsPx = mealRowHeights,
                    spacingPx = mealSpacingPx,
                    onHeight = { height ->
                        while (mealRowHeights.size <= index) mealRowHeights.add(0f)
                        mealRowHeights[index] = height
                    },
                    onDraggingChanged = { dragging ->
                        reordering = dragging
                        if (!dragging) {
                            mealDragFrom = null
                            mealDragOffset = 0f
                        }
                    },
                    onDragStart = {
                        mealDragFrom = index
                        mealDragOffset = 0f
                    },
                    onDrag = { mealDragOffset += it },
                    onMove = { from, to ->
                        viewModel.reorderMeals(selectedMeals[from].id, selectedMeals[to].id)
                    },
                ) {
                    MealCard(
                        meal = meal,
                        language = language,
                        canEdit = canEdit,
                        canWrite = canWrite,
                        t = t,
                        dragHandle = { DragHandleIcon() },
                        onEdit = { editingMeal = meal },
                        onToggle = {
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            viewModel.toggleMeal(meal)
                        },
                    )
                }
            }

            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(t("week_tasks"), style = AppTheme.heading.copy(color = AppTheme.accent), modifier = Modifier.weight(1f))
                if (canEdit) {
                    PlusCircleButton(
                        contentDescription = t("week_add_task"),
                        enabled = canSave,
                        onClick = { showAddTask = true },
                    )
                }
            }
            if (selectedTasks.isEmpty()) {
                EmptyDayCard(
                    message = t("week_no_tasks"),
                    actionLabel = if (canEdit) t("week_add_first_task") else null,
                    enabled = canSave,
                    onAction = { showAddTask = true },
                )
            }
            selectedTasks.forEachIndexed { index, task ->
                ReorderableRow(
                    enabled = canEdit && canWrite,
                    itemCount = selectedTasks.size,
                    index = index,
                    draggingIndex = taskDragFrom,
                    dragOffsetPx = taskDragOffset,
                    heightsPx = taskRowHeights,
                    spacingPx = mealSpacingPx,
                    onHeight = { height ->
                        while (taskRowHeights.size <= index) taskRowHeights.add(0f)
                        taskRowHeights[index] = height
                    },
                    onDraggingChanged = { dragging ->
                        reordering = dragging
                        if (!dragging) {
                            taskDragFrom = null
                            taskDragOffset = 0f
                        }
                    },
                    onDragStart = {
                        taskDragFrom = index
                        taskDragOffset = 0f
                    },
                    onDrag = { taskDragOffset += it },
                    onMove = { from, to ->
                        viewModel.reorderTasks(selectedTasks[from].id, selectedTasks[to].id)
                    },
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(AppTheme.card, RoundedCornerShape(12.dp))
                            .padding(14.dp),
                        verticalAlignment = Alignment.Top,
                    ) {
                        val checkScale by animateFloatAsState(if (task.completed) 1.08f else 1f, label = "task-check")
                        Checkbox(
                            checked = task.completed,
                            onCheckedChange = {
                                if (canWrite) {
                                    haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                    viewModel.toggleTask(task)
                                }
                            },
                            enabled = canWrite,
                            modifier = Modifier.scale(checkScale),
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                task.displayText(language),
                                style = AppTheme.body.copy(
                                    color = if (task.completed) AppTheme.muted else AppTheme.text,
                                    textDecoration = if (task.completed) TextDecoration.LineThrough else TextDecoration.None,
                                ),
                            )
                            if (task.translationFailed) {
                                Text(t("week_untranslated"), style = AppTheme.caption.copy(color = AppTheme.warning))
                            }
                        }
                        if (canEdit) {
                            TextButton(onClick = { editingTask = task }, enabled = canWrite) {
                                Text(t("week_edit"), style = AppTheme.caption.copy(color = AppTheme.accent))
                            }
                            DragHandleIcon()
                        }
                    }
                }
            }

            Text(t("week_notes"), style = AppTheme.heading.copy(color = AppTheme.accent))
            selectedNotes.forEach { note ->
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(AppTheme.warningBackground, RoundedCornerShape(12.dp))
                        .padding(12.dp),
                ) {
                    Text(note.displayText(language), style = AppTheme.body)
                    if (note.translationFailed) {
                        Text(t("week_untranslated"), style = AppTheme.caption.copy(color = AppTheme.warning))
                    }
                }
            }
            OutlinedTextField(
                value = noteText,
                onValueChange = { noteText = it },
                modifier = Modifier.fillMaxWidth(),
                enabled = canWrite,
                textStyle = AppTheme.body,
                placeholder = { Text(t("week_note_placeholder"), style = AppTheme.caption) },
            )
            PrimaryButton(if (saving) t("week_saving") else t("week_add_note"), enabled = canSave) {
                scope.launch {
                    if (viewModel.addNote(noteText)) {
                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        noteText = ""
                    }
                }
            }
            if (error != null && !offline) {
                Text(error ?: "", style = AppTheme.caption.copy(color = Color.Red))
            }
        }
    }

    if (showAddTask || editingTask != null) {
        TaskEditorDialog(
            task = editingTask,
            selectedDate = selectedDate,
            canWrite = canSave,
            error = error,
            t = t,
            onDismiss = {
                showAddTask = false
                editingTask = null
            },
            onSave = { id, text, repeats, days ->
                scope.launch {
                    if (viewModel.saveTask(id, text, repeats, days)) {
                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        showAddTask = false
                        editingTask = null
                    }
                }
            },
            onDelete = { task ->
                scope.launch {
                    if (viewModel.deleteTask(task)) {
                        editingTask = null
                    }
                }
            },
        )
    }

    if (showMealsOverview) {
        WeekMealsOverviewDialog(
            viewModel = viewModel,
            language = language,
            canEdit = canEdit,
            canWrite = canSave,
            t = t,
            onDismiss = { showMealsOverview = false },
        )
    }

    if (showAddMeal || editingMeal != null) {
        MealEditorDialog(
            meal = editingMeal,
            canWrite = canSave,
            error = error,
            t = t,
            onDismiss = {
                showAddMeal = false
                editingMeal = null
            },
            onSave = { existing, slot, dish, mealNotes, mealTime ->
                scope.launch {
                    if (viewModel.saveMeal(existing, slot, dish, mealNotes, mealTime)) {
                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        showAddMeal = false
                        editingMeal = null
                    }
                }
            },
            onDelete = { meal ->
                scope.launch {
                    if (viewModel.deleteMeal(meal)) {
                        editingMeal = null
                    }
                }
            },
        )
    }
}

@Composable
private fun MealCard(
    meal: WeekMeal,
    language: AppLanguage,
    canEdit: Boolean,
    canWrite: Boolean,
    t: (String) -> String,
    dragHandle: @Composable () -> Unit = {},
    onEdit: () -> Unit,
    onToggle: () -> Unit,
) {
    val cardColor by animateColorAsState(
        if (meal.cooked) AppTheme.cooked else AppTheme.card,
        label = "meal-cooked",
    )
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .background(cardColor, RoundedCornerShape(12.dp)),
    ) {
        Box(
            modifier = Modifier
                .width(4.dp)
                .height(120.dp)
                .background(AppTheme.accent)
                .align(Alignment.CenterStart),
        )
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (canEdit) {
                    dragHandle()
                }
                val slot = t("meal_${meal.slot.wire}")
                val time = meal.mealTime?.let { " · $it" } ?: ""
                val cooked = if (meal.cooked) " · ${t("week_cooked")}" else ""
                Text("$slot$time$cooked", style = AppTheme.caption.copy(color = AppTheme.accent), modifier = Modifier.weight(1f))
                if (canEdit) {
                    TextButton(onClick = onEdit, enabled = canWrite) {
                        Text(t("week_edit"), style = AppTheme.caption.copy(color = AppTheme.accent))
                    }
                }
            }
            Text(meal.displayDish(language), style = AppTheme.body)
            if (meal.notesOriginal.isNotEmpty()) {
                Text(meal.displayNotes(language), style = AppTheme.caption)
            }
            if (meal.translationFailed) {
                Text(t("week_untranslated"), style = AppTheme.caption.copy(color = AppTheme.warning))
            }
            TextButton(onClick = onToggle, enabled = canWrite) {
                Text(
                    if (meal.cooked) t("week_mark_uncooked") else t("week_mark_cooked"),
                    style = AppTheme.caption.copy(color = AppTheme.accent),
                )
            }
        }
    }
}

@Composable
private fun TaskEditorDialog(
    task: WeekTask?,
    selectedDate: String,
    canWrite: Boolean,
    error: String?,
    t: (String) -> String,
    onDismiss: () -> Unit,
    onSave: (String?, String, Boolean, List<Boolean>) -> Unit,
    onDelete: (WeekTask) -> Unit,
) {
    var text by remember { mutableStateOf(task?.originalText ?: "") }
    var repeats by remember { mutableStateOf(task?.repeatsWeekly ?: false) }
    val days = remember {
        mutableStateListOf<Boolean>().also { list ->
            val initial = task?.repeatDays?.takeIf { it.size == 7 }
                ?: List(7) { index -> index == WeekCalendar.weekdayIndexMonday0(selectedDate) }
            list.addAll(initial)
        }
    }
    ThemedEditorDialog(
        title = if (task == null) t("week_add_task") else t("week_edit"),
        cancelLabel = t("common_cancel"),
        saveLabel = if (canWrite) t("common_save") else t("week_saving"),
        saveEnabled = text.trim().isNotEmpty() && canWrite,
        onDismiss = onDismiss,
        onSave = { onSave(task?.id, text, repeats, days.toList()) },
    ) {
        ThemedEditorField(value = text, onValueChange = { text = it }, placeholder = t("week_task_placeholder"))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(AppTheme.card, RoundedCornerShape(12.dp))
                .padding(horizontal = 12.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(t("week_repeats_weekly"), style = AppTheme.body, modifier = Modifier.weight(1f))
            Switch(
                checked = repeats,
                onCheckedChange = { repeats = it },
                colors = SwitchDefaults.colors(checkedTrackColor = AppTheme.accent),
            )
        }
        if (repeats) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(AppTheme.card, RoundedCornerShape(12.dp))
                    .padding(horizontal = 12.dp, vertical = 4.dp),
            ) {
                (0..6).forEach { index ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(weekdayLabel(index, t), style = AppTheme.caption, modifier = Modifier.weight(1f))
                        Switch(
                            checked = days[index],
                            onCheckedChange = { days[index] = it },
                            colors = SwitchDefaults.colors(checkedTrackColor = AppTheme.accent),
                        )
                    }
                }
            }
        }
        if (error != null) {
            Text(error, style = AppTheme.caption.copy(color = Color.Red))
        }
        if (task != null) {
            TextButton(onClick = { onDelete(task) }, enabled = canWrite) {
                Text(t("week_delete_task"), style = AppTheme.caption.copy(color = Color.Red))
            }
        }
    }
}

@Composable
private fun MealEditorDialog(
    meal: WeekMeal?,
    canWrite: Boolean,
    error: String?,
    t: (String) -> String,
    onDismiss: () -> Unit,
    onSave: (WeekMeal?, MealSlot, String, String, String?) -> Unit,
    onDelete: (WeekMeal) -> Unit,
) {
    var slot by remember { mutableStateOf(meal?.slot ?: MealSlot.DINNER) }
    var dish by remember { mutableStateOf(meal?.dishOriginal ?: "") }
    var notes by remember { mutableStateOf(meal?.notesOriginal ?: "") }
    var mealTime by remember { mutableStateOf(meal?.mealTime ?: "") }
    ThemedEditorDialog(
        title = if (meal == null) t("week_add_meal") else t("week_edit"),
        cancelLabel = t("common_cancel"),
        saveLabel = if (canWrite) t("common_save") else t("week_saving"),
        saveEnabled = dish.trim().isNotEmpty() && canWrite,
        onDismiss = onDismiss,
        onSave = { onSave(meal, slot, dish, notes, mealTime) },
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            MealSlot.entries.forEach { option ->
                val selected = slot == option
                Text(
                    t("meal_${option.wire}"),
                    style = AppTheme.caption.copy(color = if (selected) Color.White else AppTheme.text),
                    modifier = Modifier
                        .weight(1f)
                        .background(if (selected) AppTheme.header else AppTheme.dayIdle, RoundedCornerShape(10.dp))
                        .clickable(enabled = meal == null) { slot = option }
                        .padding(vertical = 10.dp),
                    textAlign = TextAlign.Center,
                )
            }
        }
        ThemedEditorField(value = dish, onValueChange = { dish = it }, placeholder = t("week_dish_placeholder"))
        ThemedEditorField(value = notes, onValueChange = { notes = it }, placeholder = t("week_meal_notes_placeholder"))
        ThemedEditorField(value = mealTime, onValueChange = { mealTime = it }, placeholder = t("week_meal_time_placeholder"))
        if (error != null) {
            Text(error, style = AppTheme.caption.copy(color = Color.Red))
        }
        if (meal != null) {
            TextButton(onClick = { onDelete(meal) }, enabled = canWrite) {
                Text(t("week_delete_meal"), style = AppTheme.caption.copy(color = Color.Red))
            }
        }
    }
}

@Composable
private fun ThemedEditorDialog(
    title: String,
    cancelLabel: String,
    saveLabel: String,
    saveEnabled: Boolean,
    onDismiss: () -> Unit,
    onSave: () -> Unit,
    content: @Composable () -> Unit,
) {
    Dialog(onDismissRequest = onDismiss) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(AppTheme.background, RoundedCornerShape(16.dp)),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(AppTheme.header, RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp))
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TextButton(onClick = onDismiss) {
                    Text(cancelLabel, style = AppTheme.caption.copy(color = Color.White))
                }
                Text(
                    title,
                    style = AppTheme.heading.copy(color = Color.White),
                    modifier = Modifier.weight(1f),
                )
                TextButton(onClick = onSave, enabled = saveEnabled) {
                    Text(saveLabel, style = AppTheme.caption.copy(color = Color.White.copy(alpha = if (saveEnabled) 1f else 0.45f)))
                }
            }
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                content()
                Button(
                    onClick = onSave,
                    enabled = saveEnabled,
                    modifier = Modifier.fillMaxWidth(),
                    colors = ButtonDefaults.buttonColors(containerColor = AppTheme.header),
                    shape = RoundedCornerShape(12.dp),
                ) {
                    Text(saveLabel, style = AppTheme.body.copy(color = Color.White), modifier = Modifier.padding(vertical = 6.dp))
                }
            }
        }
    }
}

@Composable
private fun ThemedEditorField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
) {
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        modifier = Modifier.fillMaxWidth(),
        textStyle = AppTheme.body,
        placeholder = { Text(placeholder, style = AppTheme.caption) },
        shape = RoundedCornerShape(12.dp),
        colors = OutlinedTextFieldDefaults.colors(
            focusedContainerColor = AppTheme.card,
            unfocusedContainerColor = AppTheme.card,
            focusedBorderColor = AppTheme.accent,
            unfocusedBorderColor = AppTheme.dayIdle,
            cursorColor = AppTheme.accent,
        ),
    )
}

@Composable
private fun PlusCircleButton(
    contentDescription: String,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .size(44.dp)
            .clip(CircleShape)
            .background(if (enabled) AppTheme.accent else AppTheme.accent.copy(alpha = 0.45f))
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = Icons.Filled.Add,
            contentDescription = contentDescription,
            tint = Color.White,
        )
    }
}

@Composable
private fun EmptyDayCard(
    message: String,
    actionLabel: String?,
    enabled: Boolean,
    onAction: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(AppTheme.card, RoundedCornerShape(12.dp))
            .border(1.5.dp, AppTheme.accent.copy(alpha = 0.35f), RoundedCornerShape(12.dp))
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(message, style = AppTheme.body.copy(color = AppTheme.muted))
        if (actionLabel != null) {
            TextButton(onClick = onAction, enabled = enabled) {
                Icon(
                    imageVector = Icons.Filled.Add,
                    contentDescription = null,
                    tint = AppTheme.accent,
                    modifier = Modifier.size(16.dp),
                )
                Spacer(modifier = Modifier.width(6.dp))
                Text(actionLabel, style = AppTheme.caption.copy(color = AppTheme.accent))
            }
        }
    }
}

@Composable
private fun DragHandleIcon() {
    Icon(
        imageVector = Icons.Filled.DragHandle,
        contentDescription = AppServices.sessionStore.t("week_drag"),
        tint = AppTheme.muted,
    )
}

@Composable
private fun ReorderableRow(
    enabled: Boolean,
    itemCount: Int,
    index: Int,
    draggingIndex: Int?,
    dragOffsetPx: Float,
    heightsPx: List<Float>,
    spacingPx: Float,
    onHeight: (Float) -> Unit,
    onDraggingChanged: (Boolean) -> Unit,
    onDragStart: () -> Unit,
    onDrag: (Float) -> Unit,
    onMove: (Int, Int) -> Unit,
    content: @Composable () -> Unit,
) {
    val fallbackHeightPx = with(LocalDensity.current) { 72.dp.toPx() }
    val heights = List(itemCount) { itemIndex ->
        heightsPx.getOrNull(itemIndex)?.takeIf { it > 0f } ?: fallbackHeightPx
    }
    val target = draggingIndex?.let {
        reorderDropIndex(from = it, dragOffsetPx = dragOffsetPx, heightsPx = heights, spacingPx = spacingPx)
    }
    val draggedHeight = draggingIndex?.let { heights.getOrNull(it) } ?: fallbackHeightPx
    val shift = when {
        draggingIndex == null || target == null || index == draggingIndex -> 0f
        draggingIndex < target && index > draggingIndex && index <= target -> -(draggedHeight + spacingPx)
        draggingIndex > target && index < draggingIndex && index >= target -> draggedHeight + spacingPx
        else -> 0f
    }
    val offsetY = if (draggingIndex == index) dragOffsetPx else shift
    var localOffset by remember { mutableFloatStateOf(0f) }
    val heightsState = rememberUpdatedState(heights)
    Box(
        modifier = Modifier
            .onGloballyPositioned { onHeight(it.size.height.toFloat()) }
            .offset { IntOffset(0, offsetY.roundToInt()) }
            .then(
                if (enabled) {
                    Modifier.pointerInput(index, itemCount, enabled) {
                        detectDragGestures(
                            onDragStart = {
                                localOffset = 0f
                                onDragStart()
                                onDraggingChanged(true)
                            },
                            onDrag = { change, amount ->
                                change.consume()
                                localOffset += amount.y
                                onDrag(amount.y)
                            },
                            onDragEnd = {
                                val dropTarget = reorderDropIndex(
                                    from = index,
                                    dragOffsetPx = localOffset,
                                    heightsPx = heightsState.value,
                                    spacingPx = spacingPx,
                                )
                                if (dropTarget != index) onMove(index, dropTarget)
                                onDraggingChanged(false)
                            },
                            onDragCancel = {
                                onDraggingChanged(false)
                            },
                        )
                    }
                } else {
                    Modifier
                },
            ),
    ) {
        content()
    }
}

private fun weekdayLabel(index: Int, t: (String) -> String): String {
    val keys = listOf("day_mon", "day_tue", "day_wed", "day_thu", "day_fri", "day_sat", "day_sun")
    return t(keys[index])
}
