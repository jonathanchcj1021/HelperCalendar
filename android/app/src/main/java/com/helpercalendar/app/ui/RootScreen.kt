package com.helpercalendar.app.ui

import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.Payments
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.viewmodel.compose.viewModel
import com.helpercalendar.app.AppServices
import com.helpercalendar.app.SalaryViewModel
import com.helpercalendar.app.UserRole
import com.helpercalendar.app.ui.theme.AppTheme

@Composable
fun RootScreen() {
    val session by AppServices.sessionStore.session.collectAsState()
    val language by AppServices.sessionStore.language.collectAsState()
    val t = { key: String -> AppServices.sessionStore.t(key) }

    var selectedTab by rememberSaveable { mutableIntStateOf(0) }
    if (session == null) {
        AuthScreen()
        return
    }
    val showSalary = session?.role == UserRole.EMPLOYER
    Scaffold(
        containerColor = AppTheme.background,
        bottomBar = {
            NavigationBar(containerColor = AppTheme.card) {
                NavigationBarItem(
                    selected = selectedTab == 0,
                    onClick = { selectedTab = 0 },
                    icon = { Icon(Icons.Filled.DateRange, contentDescription = t("tab_week")) },
                    label = { Text(t("tab_week"), style = AppTheme.caption) },
                )
                NavigationBarItem(
                    selected = selectedTab == 1,
                    onClick = { selectedTab = 1 },
                    icon = { Icon(Icons.Filled.CheckCircle, contentDescription = t("tab_progress")) },
                    label = { Text(t("tab_progress"), style = AppTheme.caption) },
                )
                if (showSalary) {
                    NavigationBarItem(
                        selected = selectedTab == 2,
                        onClick = { selectedTab = 2 },
                        icon = { Icon(Icons.Filled.Payments, contentDescription = t("tab_salary")) },
                        label = { Text(t("tab_salary"), style = AppTheme.caption) },
                    )
                }
                NavigationBarItem(
                    selected = selectedTab == 3,
                    onClick = { selectedTab = 3 },
                    icon = { Icon(Icons.Filled.Settings, contentDescription = t("tab_settings")) },
                    label = { Text(t("tab_settings"), style = AppTheme.caption) },
                )
            }
        },
    ) { padding ->
        when (selectedTab) {
            0 -> WeekScreen(modifier = Modifier.padding(padding), language = language, viewModel = viewModel(key = "week"))
            1 -> ProgressScreen(modifier = Modifier.padding(padding), language = language, viewModel = viewModel(key = "progress"))
            2 -> if (showSalary) {
                SalaryScreen(
                    modifier = Modifier.padding(padding),
                    language = language,
                    viewModel = viewModel<SalaryViewModel>(key = "salary"),
                )
            } else {
                SettingsScreen(modifier = Modifier.padding(padding), language = language)
            }
            else -> SettingsScreen(modifier = Modifier.padding(padding), language = language)
        }
    }
}
