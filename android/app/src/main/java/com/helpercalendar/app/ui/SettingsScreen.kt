package com.helpercalendar.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.material3.TextButton
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import com.helpercalendar.app.ApiClientError
import com.helpercalendar.app.AppLanguage
import com.helpercalendar.app.AppServices
import com.helpercalendar.app.UserRole
import com.helpercalendar.app.ui.theme.AppTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
fun SettingsScreen(
    modifier: Modifier = Modifier,
    language: AppLanguage,
) {
    val t = { key: String -> AppServices.sessionStore.t(key) }
    val session by AppServices.sessionStore.session.collectAsState()
    var rotatedCode by remember { mutableStateOf<String?>(null) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val clipboard = LocalClipboardManager.current
    val householdLabel = session?.householdCode?.takeIf { it.isNotBlank() } ?: session?.householdId.orEmpty()

    Column(modifier = modifier.fillMaxSize().background(AppTheme.background)) {
        Text(
            t("settings_title"),
            style = AppTheme.title,
            modifier = Modifier
                .fillMaxWidth()
                .background(AppTheme.header)
                .padding(20.dp),
        )
        Column(
            modifier = Modifier
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            Text(t("settings_language"), style = AppTheme.heading)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(
                    selected = language == AppLanguage.ZH_HANT,
                    onClick = { AppServices.sessionStore.setLanguage(AppLanguage.ZH_HANT) },
                    label = { Text("繁體中文", style = AppTheme.caption) },
                )
                FilterChip(
                    selected = language == AppLanguage.EN,
                    onClick = { AppServices.sessionStore.setLanguage(AppLanguage.EN) },
                    label = { Text("English", style = AppTheme.caption) },
                )
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(AppTheme.card, RoundedCornerShape(12.dp))
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(t("auth_household_id"), style = AppTheme.heading)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(householdLabel, style = AppTheme.heading, modifier = Modifier.weight(1f))
                    TextButton(onClick = { clipboard.setText(AnnotatedString(householdLabel)) }) {
                        Text(t("common_copy"), style = AppTheme.caption.copy(color = AppTheme.accent))
                    }
                }
                Text(
                    if (session?.role == UserRole.HELPER) t("role_helper") else t("role_family"),
                    style = AppTheme.body,
                )
            }

            if (session?.role == UserRole.EMPLOYER) {
                Text(t("settings_invite"), style = AppTheme.heading)
                Text(t("settings_invite_hint"), style = AppTheme.caption)
                PrimaryButton(t("settings_rotate_invite"), enabled = !busy) {
                    scope.launch {
                        errorMessage = null
                        busy = true
                        try {
                            val response = withContext(Dispatchers.IO) { AppServices.api.rotateHelperCode() }
                            rotatedCode = response.helperCode
                        } catch (_: ApiClientError.Offline) {
                            errorMessage = t("error_offline_write")
                        } catch (_: Exception) {
                            errorMessage = t("error_save_failed")
                        } finally {
                            busy = false
                        }
                    }
                }
                rotatedCode?.let { code ->
                    Text("${t("auth_invite_code")}: $code", style = AppTheme.title.copy(color = AppTheme.header))
                    Text(t("auth_invite_once"), style = AppTheme.caption)
                }
            }

            PrimaryButton(t("settings_logout"), enabled = !busy) {
                scope.launch {
                    busy = true
                    try {
                        withContext(Dispatchers.IO) { AppServices.api.logout() }
                    } catch (_: Exception) {
                        // Revoke is best-effort; local session must still be cleared.
                    } finally {
                        busy = false
                        AppServices.sessionStore.clear()
                    }
                }
            }
            errorMessage?.let {
                Text(it, style = AppTheme.caption.copy(color = Color.Red))
            }
        }
    }
}
