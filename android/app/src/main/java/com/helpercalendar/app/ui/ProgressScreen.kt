package com.helpercalendar.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.helpercalendar.app.AppLanguage
import com.helpercalendar.app.AppServices
import com.helpercalendar.app.UserRole
import com.helpercalendar.app.WeekCalendar
import com.helpercalendar.app.WeekViewModel
import com.helpercalendar.app.displayText
import com.helpercalendar.app.ui.theme.AppTheme

@Composable
fun ProgressScreen(
    modifier: Modifier = Modifier,
    language: AppLanguage,
    viewModel: WeekViewModel = viewModel(),
) {
    val t = { key: String -> AppServices.sessionStore.t(key) }
    val offline by viewModel.offline.collectAsState()
    val weekStart by viewModel.weekStart.collectAsState()
    val tasks by viewModel.tasks.collectAsState()
    val meals by viewModel.meals.collectAsState()
    val notes by viewModel.notes.collectAsState()
    val role by viewModel.role.collectAsState()

    DisposableEffect(Unit) {
        viewModel.startVisibleSession()
        onDispose { viewModel.stopVisibleSession() }
    }

    Column(modifier = modifier.fillMaxSize().background(AppTheme.background)) {
        Text(
            t("progress_title"),
            style = AppTheme.title,
            modifier = Modifier
                .fillMaxWidth()
                .background(AppTheme.header)
                .padding(20.dp),
        )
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
        Column(
            modifier = Modifier
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Text(
                if (role == UserRole.HELPER) t("progress_helper_intro") else t("progress_family_intro"),
                style = AppTheme.body,
            )
            WeekCalendar.datesInWeek(weekStart).forEach { date ->
                val dayTasks = tasks.filter { it.date == date }
                val dayMeals = meals.filter { it.date == date }
                val dayNotes = notes.filter { it.noteDate == date }
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(AppTheme.card, RoundedCornerShape(12.dp))
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        WeekCalendar.progressLabel(date, language),
                        style = AppTheme.heading.copy(color = AppTheme.header),
                    )
                    Text("${t("week_tasks")}: ${dayTasks.count { it.completed }}/${dayTasks.size}", style = AppTheme.body)
                    Text("${t("week_cooked")}: ${dayMeals.count { it.cooked }}/${dayMeals.size}", style = AppTheme.body)
                    dayNotes.forEach { note ->
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .background(AppTheme.warningBackground, RoundedCornerShape(10.dp))
                                .padding(10.dp),
                        ) {
                            Text(note.displayText(language), style = AppTheme.caption)
                            if (note.translationFailed) {
                                Text(t("week_untranslated"), style = AppTheme.caption.copy(color = AppTheme.warning))
                            }
                        }
                    }
                }
            }
        }
    }
}
