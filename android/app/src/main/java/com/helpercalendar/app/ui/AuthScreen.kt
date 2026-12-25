package com.helpercalendar.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.TextButton
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.helpercalendar.app.AppServices
import com.helpercalendar.app.AuthViewModel
import com.helpercalendar.app.ui.theme.AppTheme

@Composable
fun AuthScreen(viewModel: AuthViewModel = viewModel()) {
    val language by AppServices.sessionStore.language.collectAsState()
    val t = { key: String -> AppServices.sessionStore.t(key) }
    var path by rememberSaveable { mutableIntStateOf(0) }
    val pin by viewModel.pin.collectAsState()
    val helperCode by viewModel.helperCode.collectAsState()
    val householdId by viewModel.householdId.collectAsState()
    val error by viewModel.errorMessage.collectAsState()
    val busy by viewModel.isBusy.collectAsState()
    val createdCode by viewModel.createdHelperCode.collectAsState()
    val createdHousehold by viewModel.createdHouseholdCode.collectAsState()
    val clipboard = LocalClipboardManager.current

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(AppTheme.background)
            .verticalScroll(rememberScrollState())
            .padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(AppTheme.header, RoundedCornerShape(16.dp))
                .padding(20.dp),
        ) {
            Text(t("app_name"), style = AppTheme.title)
            Spacer(Modifier.height(8.dp))
            Text(t("auth_subtitle"), style = AppTheme.caption.copy(color = Color.White.copy(alpha = 0.85f)))
        }

        PrimaryTabRow(selectedTabIndex = path, containerColor = AppTheme.card) {
            Tab(selected = path == 0, onClick = { path = 0 }, text = { Text(t("auth_family_pin"), style = AppTheme.caption) })
            Tab(selected = path == 1, onClick = { path = 1 }, text = { Text(t("auth_helper_invite"), style = AppTheme.caption) })
        }

        if (path == 0) {
            LabeledField(t("auth_pin"), pin, KeyboardType.Number) { viewModel.setPin(it) }
            PrimaryButton(t("auth_create_household"), enabled = !busy) { viewModel.createHousehold() }
            HorizontalDivider()
            Text(t("auth_join_family"), style = AppTheme.heading)
            LabeledField(t("auth_household_id"), householdId, KeyboardType.Ascii) { viewModel.setHouseholdId(it) }
            PrimaryButton(t("auth_join_with_pin"), enabled = !busy) { viewModel.joinAsEmployer() }
        } else {
            Text(t("auth_helper_hint"), style = AppTheme.caption)
            LabeledField(t("auth_household_id"), householdId, KeyboardType.Ascii) { viewModel.setHouseholdId(it) }
            LabeledField(t("auth_invite_code"), helperCode, KeyboardType.Number) { viewModel.setHelperCode(it) }
            PrimaryButton(t("auth_join_as_helper"), enabled = !busy) { viewModel.joinAsHelper() }
        }

        if (error != null) {
            Text(error ?: "", style = AppTheme.body.copy(color = Color.Red))
        }

        if (createdCode != null) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(AppTheme.card, RoundedCornerShape(12.dp))
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(t("auth_created"), style = AppTheme.heading)
                if (createdHousehold != null) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            "${t("auth_household_id")}: $createdHousehold",
                            style = AppTheme.heading,
                            modifier = Modifier.weight(1f),
                        )
                        TextButton(onClick = { clipboard.setText(AnnotatedString(createdHousehold ?: "")) }) {
                            Text(t("common_copy"), style = AppTheme.caption.copy(color = AppTheme.accent))
                        }
                    }
                }
                Text("${t("auth_invite_code")}: $createdCode", style = AppTheme.body)
                Text(t("auth_invite_once"), style = AppTheme.caption)
                PrimaryButton(t("auth_continue")) { viewModel.confirmCreatedHousehold() }
            }
        }
        // Keep language in composition so labels refresh after a later settings change.
        language.tag
    }
}

@Composable
fun LabeledField(
    title: String,
    value: String,
    keyboardType: KeyboardType,
    onValueChange: (String) -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, style = AppTheme.caption)
        OutlinedTextField(
            value = value,
            onValueChange = onValueChange,
            modifier = Modifier.fillMaxWidth(),
            textStyle = AppTheme.body,
            keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
            singleLine = true,
        )
    }
}

@Composable
fun PrimaryButton(label: String, enabled: Boolean = true, onClick: () -> Unit) {
    Button(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.fillMaxWidth(),
        colors = ButtonDefaults.buttonColors(containerColor = AppTheme.header),
        shape = RoundedCornerShape(12.dp),
    ) {
        Text(label, style = AppTheme.body.copy(color = Color.White), modifier = Modifier.padding(vertical = 6.dp))
    }
}
