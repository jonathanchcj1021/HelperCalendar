package com.helpercalendar.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class AuthViewModel @JvmOverloads constructor(
    private val api: ApiClient = AppServices.api,
    private val sessionStore: SessionStore = AppServices.sessionStore,
) : ViewModel() {
    private val _householdId = MutableStateFlow(sessionStore.lastHouseholdId.value)
    val householdId: StateFlow<String> = _householdId.asStateFlow()

    private val _pin = MutableStateFlow("")
    val pin: StateFlow<String> = _pin.asStateFlow()

    private val _helperCode = MutableStateFlow("")
    val helperCode: StateFlow<String> = _helperCode.asStateFlow()

    private val _isBusy = MutableStateFlow(false)
    val isBusy: StateFlow<Boolean> = _isBusy.asStateFlow()

    private val _errorMessage = MutableStateFlow<String?>(null)
    val errorMessage: StateFlow<String?> = _errorMessage.asStateFlow()

    private val _createdHelperCode = MutableStateFlow<String?>(null)
    val createdHelperCode: StateFlow<String?> = _createdHelperCode.asStateFlow()

    private val _createdHouseholdId = MutableStateFlow<String?>(null)
    val createdHouseholdId: StateFlow<String?> = _createdHouseholdId.asStateFlow()

    private val _createdHouseholdCode = MutableStateFlow<String?>(null)
    val createdHouseholdCode: StateFlow<String?> = _createdHouseholdCode.asStateFlow()

    private var pendingSession: SessionState? = null

    fun setHouseholdId(value: String) {
        _householdId.value = value
    }

    fun setPin(value: String) {
        _pin.value = value.filter { it.isDigit() }.take(6)
    }

    fun setHelperCode(value: String) {
        _helperCode.value = value.filter { it.isDigit() }.take(6)
    }

    fun createHousehold() {
        _errorMessage.value = null
        if (!PIN_REGEX.matches(_pin.value)) {
            _errorMessage.value = sessionStore.t("error_pin_format")
            return
        }
        viewModelScope.launch {
            _isBusy.value = true
            try {
                val response = withContext(Dispatchers.IO) { api.createHousehold(_pin.value) }
                pendingSession = SessionState(
                    sessionToken = response.sessionToken,
                    role = roleFromWire(response.role),
                    householdId = response.householdId,
                    householdCode = response.householdCode,
                )
                _createdHelperCode.value = response.helperCode
                _createdHouseholdId.value = response.householdId
                _createdHouseholdCode.value = response.householdCode ?: response.householdId
                sessionStore.setLastHouseholdId(response.householdCode ?: response.householdId)
                _pin.value = ""
            } catch (error: Exception) {
                _errorMessage.value = localizedAuthError(error)
            } finally {
                _isBusy.value = false
            }
        }
    }

    fun joinAsEmployer() {
        _errorMessage.value = null
        if (!PIN_REGEX.matches(_pin.value)) {
            _errorMessage.value = sessionStore.t("error_pin_format")
            return
        }
        join(UserRole.EMPLOYER, _pin.value)
    }

    fun joinAsHelper() {
        _errorMessage.value = null
        if (!INVITE_REGEX.matches(_helperCode.value)) {
            _errorMessage.value = sessionStore.t("error_invite_format")
            return
        }
        join(UserRole.HELPER, _helperCode.value)
    }

    fun confirmCreatedHousehold() {
        val session = pendingSession ?: return
        sessionStore.save(session)
        pendingSession = null
    }

    private fun join(mode: UserRole, secret: String) {
        val trimmedId = _householdId.value.trim()
        if (trimmedId.isEmpty()) {
            _errorMessage.value = sessionStore.t("error_household_required")
            return
        }
        viewModelScope.launch {
            _isBusy.value = true
            try {
                val response = withContext(Dispatchers.IO) {
                    api.joinHousehold(mode, secret, trimmedId)
                }
                sessionStore.save(
                    SessionState(
                        sessionToken = response.sessionToken,
                        role = roleFromWire(response.role),
                        householdId = response.householdId,
                        householdCode = response.householdCode,
                    ),
                )
                _pin.value = ""
                _helperCode.value = ""
            } catch (error: Exception) {
                _errorMessage.value = localizedAuthError(error)
            } finally {
                _isBusy.value = false
            }
        }
    }

    private fun localizedAuthError(error: Exception): String {
        return when (error) {
            is ApiClientError.Offline -> sessionStore.t("error_offline")
            is ApiClientError.Server -> when (error.code) {
                "INVALID_PIN", "INVALID_PIN_FORMAT" -> sessionStore.t("error_invalid_pin")
                "INVALID_INVITE" -> sessionStore.t("error_invalid_invite")
                else -> sessionStore.t("error_join_failed")
            }
            else -> sessionStore.t("error_join_failed")
        }
    }

    companion object {
        private val PIN_REGEX = Regex("^[0-9]{4,6}$")
        private val INVITE_REGEX = Regex("^[0-9]{6}$")
    }
}
