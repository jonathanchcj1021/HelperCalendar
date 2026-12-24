package com.helpercalendar.app.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import coil.compose.AsyncImage
import com.helpercalendar.app.AppLanguage
import com.helpercalendar.app.AppServices
import com.helpercalendar.app.SalaryPayment
import com.helpercalendar.app.SalaryViewModel
import com.helpercalendar.app.WeekCalendar
import com.helpercalendar.app.ui.theme.AppTheme
import kotlinx.coroutines.launch
import java.io.ByteArrayOutputStream
import java.time.Month
import java.time.format.TextStyle
import java.util.Locale

@Composable
fun SalaryScreen(
    modifier: Modifier = Modifier,
    language: AppLanguage,
    viewModel: SalaryViewModel = viewModel(),
) {
    val t = { key: String -> AppServices.sessionStore.t(key) }
    val year by viewModel.year.collectAsState()
    val payments by viewModel.payments.collectAsState()
    val error by viewModel.errorMessage.collectAsState()
    val offline by viewModel.offline.collectAsState()
    var editingMonth by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) { viewModel.loadYear() }

    Column(modifier = modifier.fillMaxSize().background(AppTheme.background)) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(AppTheme.header)
                .padding(20.dp),
        ) {
            Text(t("salary_title"), style = AppTheme.title)
            Text(t("salary_subtitle"), style = AppTheme.caption.copy(color = Color.White.copy(alpha = 0.8f)))
        }
        if (offline) {
            Text(
                t("error_offline"),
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
                .padding(horizontal = 20.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TextButton(onClick = { viewModel.changeYear(-1) }) { Text("<", style = AppTheme.heading) }
            Text("$year", style = AppTheme.heading, modifier = Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            TextButton(onClick = { viewModel.changeYear(1) }) { Text(">", style = AppTheme.heading) }
        }
        Column(
            modifier = Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            viewModel.months.forEach { month ->
                val payment = payments.firstOrNull { it.payMonth == month }
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(AppTheme.card, RoundedCornerShape(12.dp))
                        .clickable { editingMonth = month }
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(monthLabel(month, language), style = AppTheme.heading.copy(color = AppTheme.header))
                    if (payment != null) {
                        Text("HK$ ${payment.amountHkd}", style = AppTheme.body)
                        Text(
                            "${t("salary_paid_on")} ${payment.paidOn} · ${payment.receipts.size} ${t("salary_photos")}",
                            style = AppTheme.caption,
                        )
                    } else {
                        Text(t("salary_unrecorded"), style = AppTheme.body.copy(color = AppTheme.muted))
                    }
                }
            }
            if (error != null) {
                Text(error ?: "", style = AppTheme.caption.copy(color = Color.Red))
            }
        }
    }

    editingMonth?.let { month ->
        SalaryEditorDialog(
            payMonth = month,
            payment = payments.firstOrNull { it.payMonth == month },
            viewModel = viewModel,
            t = t,
            onDismiss = { editingMonth = null },
        )
    }
}

@Composable
private fun SalaryEditorDialog(
    payMonth: String,
    payment: SalaryPayment?,
    viewModel: SalaryViewModel,
    t: (String) -> String,
    onDismiss: () -> Unit,
) {
    var amount by remember { mutableStateOf(payment?.amountHkd ?: "") }
    var paidOn by remember { mutableStateOf(payment?.paidOn ?: WeekCalendar.todayString()) }
    var note by remember { mutableStateOf(payment?.note ?: "") }
    val saving by viewModel.saving.collectAsState()
    val error by viewModel.errorMessage.collectAsState()
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val bytes = context.contentResolver.openInputStream(uri)?.use { input ->
                val bitmap = BitmapFactory.decodeStream(input) ?: return@use null
                val output = ByteArrayOutputStream()
                bitmap.compress(Bitmap.CompressFormat.JPEG, 82, output)
                output.toByteArray()
            }
            if (bytes != null) {
                viewModel.uploadReceipt(payMonth, bytes)
            }
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(payMonth, style = AppTheme.heading) },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(value = amount, onValueChange = { amount = it }, label = { Text(t("salary_amount")) })
                OutlinedTextField(value = paidOn, onValueChange = { paidOn = it }, label = { Text(t("salary_paid_on")) })
                OutlinedTextField(value = note, onValueChange = { note = it }, label = { Text(t("salary_note")) })
                if (payment == null) {
                    Text(t("salary_save_before_upload"), style = AppTheme.caption)
                } else {
                    Text(t("salary_receipts"), style = AppTheme.caption)
                    Row(
                        modifier = Modifier.horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        payment.receipts.forEach { receipt ->
                            Column {
                                AsyncImage(
                                    model = receipt.url,
                                    contentDescription = t("salary_receipts"),
                                    modifier = Modifier.size(72.dp),
                                )
                                TextButton(onClick = { scope.launch { viewModel.deleteReceipt(receipt) } }) {
                                    Text(t("salary_delete_receipt"), style = AppTheme.caption.copy(color = Color.Red))
                                }
                            }
                        }
                    }
                    if (payment.receipts.size < 5) {
                        TextButton(
                            onClick = {
                                picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                            },
                            enabled = !saving,
                        ) {
                            Text(t("salary_upload"), style = AppTheme.caption.copy(color = AppTheme.accent))
                        }
                    }
                }
                if (error != null) {
                    Text(error ?: "", style = AppTheme.caption.copy(color = Color.Red))
                }
                if (payment != null) {
                    TextButton(
                        onClick = {
                            scope.launch {
                                if (viewModel.deletePayment(payMonth)) onDismiss()
                            }
                        },
                    ) {
                        Text(t("salary_delete"), style = AppTheme.caption.copy(color = Color.Red))
                    }
                }
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    scope.launch {
                        viewModel.savePayment(payMonth, amount, paidOn, note)
                    }
                },
                enabled = amount.trim().isNotEmpty() && !saving,
            ) { Text(t("common_save")) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(t("common_cancel")) }
        },
    )
}

private fun monthLabel(month: String, language: AppLanguage): String {
    val monthNumber = month.takeLast(2).toIntOrNull() ?: return month
    return if (language == AppLanguage.ZH_HANT) {
        "${monthNumber}月"
    } else {
        Month.of(monthNumber).getDisplayName(TextStyle.FULL, Locale.ENGLISH)
    }
}
