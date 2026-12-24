package com.helpercalendar.app

import android.content.Context
import android.content.SharedPreferences
import android.content.res.Configuration
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.util.Locale

class SessionStore(context: Context) {
    private val appContext = context.applicationContext
    private val prefs: SharedPreferences =
        appContext.getSharedPreferences("helpercalendar", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }

    private val _session = MutableStateFlow(loadSession())
    val session: StateFlow<SessionState?> = _session.asStateFlow()

    private val _language = MutableStateFlow(loadLanguage())
    val language: StateFlow<AppLanguage> = _language.asStateFlow()

    private val _lastHouseholdId = MutableStateFlow(prefs.getString(HOUSEHOLD_KEY, "") ?: "")
    val lastHouseholdId: StateFlow<String> = _lastHouseholdId.asStateFlow()

    fun save(session: SessionState) {
        _session.value = session
        val displayCode = session.householdCode?.takeIf { it.isNotBlank() } ?: session.householdId
        _lastHouseholdId.value = displayCode
        prefs.edit()
            .putString(SESSION_KEY, json.encodeToString(StoredSession.from(session)))
            .putString(HOUSEHOLD_KEY, displayCode)
            .apply()
    }

    fun updateHouseholdCode(code: String) {
        val current = _session.value ?: return
        save(current.copy(householdCode = code))
    }

    fun clear() {
        _session.value = null
        prefs.edit().remove(SESSION_KEY).apply()
        AppServices.weekCache.clear()
    }

    fun setLanguage(language: AppLanguage) {
        _language.value = language
        prefs.edit().putString(LANGUAGE_KEY, language.tag).apply()
    }

    fun setLastHouseholdId(id: String) {
        _lastHouseholdId.value = id
        prefs.edit().putString(HOUSEHOLD_KEY, id).apply()
    }

    fun t(key: String): String {
        val locale = if (_language.value == AppLanguage.ZH_HANT) {
            Locale.forLanguageTag("zh-Hant")
        } else {
            Locale.ENGLISH
        }
        val config = Configuration(appContext.resources.configuration)
        config.setLocale(locale)
        val localized = appContext.createConfigurationContext(config)
        val resId = localized.resources.getIdentifier(key, "string", appContext.packageName)
        return if (resId != 0) localized.getString(resId) else key
    }

    private fun loadSession(): SessionState? {
        val raw = prefs.getString(SESSION_KEY, null) ?: return null
        return runCatching {
            json.decodeFromString<StoredSession>(raw).toSession()
        }.getOrNull()
    }

    private fun loadLanguage(): AppLanguage {
        val stored = prefs.getString(LANGUAGE_KEY, null)
        if (stored != null) return AppLanguage.fromTag(stored)
        val preferred = Locale.getDefault().language
        return if (preferred.startsWith("zh")) AppLanguage.ZH_HANT else AppLanguage.EN
    }

    @kotlinx.serialization.Serializable
    private data class StoredSession(
        val sessionToken: String,
        val role: String,
        val householdId: String,
        val householdCode: String? = null,
    ) {
        fun toSession(): SessionState = SessionState(
            sessionToken = sessionToken,
            role = roleFromWire(role),
            householdId = householdId,
            householdCode = householdCode,
        )

        companion object {
            fun from(session: SessionState): StoredSession = StoredSession(
                sessionToken = session.sessionToken,
                role = if (session.role == UserRole.HELPER) "helper" else "employer",
                householdId = session.householdId,
                householdCode = session.householdCode,
            )
        }
    }

    companion object {
        private const val SESSION_KEY = "helpercalendar.session"
        private const val LANGUAGE_KEY = "helpercalendar.language"
        private const val HOUSEHOLD_KEY = "helpercalendar.household"
    }
}
