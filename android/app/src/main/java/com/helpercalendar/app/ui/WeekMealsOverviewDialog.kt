package com.helpercalendar.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.helpercalendar.app.AppLanguage
import com.helpercalendar.app.MealSlot
import com.helpercalendar.app.WeekViewModel
import com.helpercalendar.app.displayDish
import com.helpercalendar.app.pairCopyDates
import com.helpercalendar.app.ui.theme.AppTheme
import kotlinx.coroutines.launch

@Composable
fun WeekMealsOverviewDialog(
    viewModel: WeekViewModel,
    language: AppLanguage,
    canEdit: Boolean,
    canWrite: Boolean,
    t: (String) -> String,
    onDismiss: () -> Unit,
) {
    var showCopy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(t("week_overview"), style = AppTheme.heading) },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                viewModel.weekDates.forEachIndexed { index, date ->
                    val meals = viewModel.mealsOn(date)
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(AppTheme.card, RoundedCornerShape(12.dp))
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Text("${weekdayLabel(index, t)} ${date.takeLast(2)}", style = AppTheme.heading.copy(color = AppTheme.accent))
                        if (meals.isEmpty()) {
                            Text(t("week_no_meals"), style = AppTheme.caption.copy(color = AppTheme.muted))
                        } else {
                            meals.forEach { meal ->
                                Text(
                                    "${slotLabel(meal.slot, t)}  ${meal.displayDish(language)}",
                                    style = AppTheme.body,
                                )
                            }
                        }
                    }
                }
                if (canEdit) {
                    PrimaryButton(t("week_copy_meals"), enabled = canWrite) { showCopy = true }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text(t("week_close")) }
        },
    )
    if (showCopy) {
        WeekMealsCopyDialog(
            weekDates = viewModel.weekDates,
            canWrite = canWrite,
            t = t,
            onDismiss = { showCopy = false },
            onConfirm = { sources, targets ->
                scope.launch {
                    if (viewModel.copyMeals(sources, targets)) {
                        showCopy = false
                    }
                }
            },
        )
    }
}

@Composable
private fun WeekMealsCopyDialog(
    weekDates: List<String>,
    canWrite: Boolean,
    t: (String) -> String,
    onDismiss: () -> Unit,
    onConfirm: (List<String>, List<String>) -> Unit,
) {
    var sourceDates by remember { mutableStateOf(setOf<String>()) }
    var targetDates by remember { mutableStateOf(setOf<String>()) }
    val pairs = pairCopyDates(sourceDates.toList(), targetDates.toList())
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(t("week_copy_meals"), style = AppTheme.heading) },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(t("week_copy_source"), style = AppTheme.body)
                DayToggleRow(weekDates, sourceDates, t) { date ->
                    sourceDates = sourceDates.toggle(date)
                }
                Text(t("week_copy_target"), style = AppTheme.body)
                DayToggleRow(weekDates, targetDates, t) { date ->
                    targetDates = targetDates.toggle(date)
                }
                pairs?.forEach { pair ->
                    Text("${pair.source} → ${pair.target}", style = AppTheme.caption)
                }
                Text(t("week_copy_replace_hint"), style = AppTheme.caption.copy(color = AppTheme.warning))
                if (sourceDates.isNotEmpty() && targetDates.isNotEmpty() && pairs == null) {
                    Text(t("week_copy_invalid"), style = AppTheme.caption.copy(color = Color.Red))
                }
            }
        },
        confirmButton = {
            TextButton(
                onClick = { onConfirm(sourceDates.toList(), targetDates.toList()) },
                enabled = canWrite && pairs != null,
            ) { Text(t("week_copy_confirm")) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(t("common_cancel")) }
        },
    )
}

@Composable
private fun DayToggleRow(
    weekDates: List<String>,
    selected: Set<String>,
    t: (String) -> String,
    onToggle: (String) -> Unit,
) {
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.fillMaxWidth()) {
        weekDates.forEachIndexed { index, date ->
            val on = date in selected
            Text(
                weekdayLabel(index, t),
                style = AppTheme.caption.copy(color = if (on) Color.White else AppTheme.text),
                modifier = Modifier
                    .weight(1f)
                    .background(if (on) AppTheme.header else AppTheme.dayIdle, RoundedCornerShape(8.dp))
                    .clickable { onToggle(date) }
                    .padding(vertical = 8.dp),
            )
        }
    }
}

private fun Set<String>.toggle(date: String): Set<String> =
    if (date in this) this - date else this + date

private fun weekdayLabel(index: Int, t: (String) -> String): String {
    val keys = listOf("day_mon", "day_tue", "day_wed", "day_thu", "day_fri", "day_sat", "day_sun")
    return t(keys[index])
}

private fun slotLabel(slot: MealSlot, t: (String) -> String): String = t("meal_${slot.wire}")
