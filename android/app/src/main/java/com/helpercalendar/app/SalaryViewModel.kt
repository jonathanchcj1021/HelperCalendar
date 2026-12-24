package com.helpercalendar.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.LocalDate

class SalaryViewModel @JvmOverloads constructor(
    private val api: ApiClient = AppServices.api,
    private val sessionStore: SessionStore = AppServices.sessionStore,
    private val networkMonitor: ConnectivityMonitoring = AppServices.networkMonitor,
) : ViewModel() {
    private val _year = MutableStateFlow(LocalDate.now().year)
    val year: StateFlow<Int> = _year.asStateFlow()

    private val _payments = MutableStateFlow<List<SalaryPayment>>(emptyList())
    val payments: StateFlow<List<SalaryPayment>> = _payments.asStateFlow()

    private val _offline = MutableStateFlow(false)
    val offline: StateFlow<Boolean> = _offline.asStateFlow()

    private val _saving = MutableStateFlow(false)
    val saving: StateFlow<Boolean> = _saving.asStateFlow()

    private val _errorMessage = MutableStateFlow<String?>(null)
    val errorMessage: StateFlow<String?> = _errorMessage.asStateFlow()

    val months: List<String>
        get() = (1..12).map { "%04d-%02d".format(_year.value, it) }

    fun payment(month: String): SalaryPayment? = _payments.value.firstOrNull { it.payMonth == month }

    fun loadYear() {
        viewModelScope.launch { loadYearNow() }
    }

    fun changeYear(delta: Int) {
        _year.value = _year.value + delta
        loadYear()
    }

    suspend fun savePayment(payMonth: String, amount: String, paidOn: String, note: String): Boolean {
        if (!canManageSalary(sessionStore.session.value?.role ?: UserRole.HELPER)) return false
        if (api.isOffline || !networkMonitor.isOnline) {
            _errorMessage.value = sessionStore.t("error_offline_write")
            return false
        }
        _saving.value = true
        return try {
            withContext(Dispatchers.IO) {
                api.mutateSalary(
                    buildJsonObject {
                        put("action", "upsert_payment")
                        put("pay_month", payMonth)
                        put("amount_hkd", amount)
                        put("paid_on", paidOn)
                        put("note", note)
                    },
                )
            }
            loadYearNow()
            true
        } catch (error: Exception) {
            _errorMessage.value = localizedSaveError(error)
            false
        } finally {
            _saving.value = false
        }
    }

    suspend fun deletePayment(payMonth: String): Boolean {
        _saving.value = true
        return try {
            withContext(Dispatchers.IO) {
                api.mutateSalary(
                    buildJsonObject {
                        put("action", "delete_payment")
                        put("pay_month", payMonth)
                    },
                )
            }
            loadYearNow()
            true
        } catch (error: Exception) {
            _errorMessage.value = localizedSaveError(error)
            false
        } finally {
            _saving.value = false
        }
    }

    suspend fun uploadReceipt(payMonth: String, bytes: ByteArray): Boolean {
        _saving.value = true
        return try {
            api.uploadSalaryReceipt(payMonth, bytes, "image/jpeg", "receipt.jpg")
            loadYearNow()
            true
        } catch (error: Exception) {
            _errorMessage.value = localizedSaveError(error)
            false
        } finally {
            _saving.value = false
        }
    }

    suspend fun deleteReceipt(receipt: SalaryReceipt): Boolean {
        _saving.value = true
        return try {
            withContext(Dispatchers.IO) {
                api.mutateSalary(
                    buildJsonObject {
                        put("action", "delete_receipt")
                        put("receipt_id", receipt.id)
                    },
                )
            }
            loadYearNow()
            true
        } catch (error: Exception) {
            _errorMessage.value = localizedSaveError(error)
            false
        } finally {
            _saving.value = false
        }
    }

    private suspend fun loadYearNow() {
        _offline.value = api.isOffline || !networkMonitor.isOnline
        try {
            val response = withContext(Dispatchers.IO) { api.getSalary(_year.value) }
            _year.value = response.year
            _payments.value = response.payments
            _errorMessage.value = null
        } catch (error: Exception) {
            _offline.value = api.isOffline || !networkMonitor.isOnline
            _errorMessage.value = if (error is ApiClientError.Unauthenticated) {
                sessionStore.t("error_unauthenticated")
            } else {
                sessionStore.t("error_load_salary")
            }
        }
    }

    private fun localizedSaveError(error: Exception): String {
        return if (error is ApiClientError.Unauthenticated) {
            sessionStore.t("error_unauthenticated")
        } else {
            sessionStore.t("error_save_failed")
        }
    }

    companion object {
        fun canManageSalary(role: UserRole): Boolean = role == UserRole.EMPLOYER
    }
}
