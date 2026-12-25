package com.helpercalendar.app

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

enum class MealSlot {
    BREAKFAST,
    LUNCH,
    DINNER,
    ;

    val wire: String
        get() = name.lowercase(Locale.US)

    companion object {
        fun fromWire(value: String): MealSlot = when (value.lowercase(Locale.US)) {
            "breakfast" -> BREAKFAST
            "dinner" -> DINNER
            else -> LUNCH
        }
    }
}

enum class AppLanguage(val tag: String) {
    ZH_HANT("zh-Hant"),
    EN("en"),
    ;

    companion object {
        fun fromTag(tag: String?): AppLanguage = if (tag == ZH_HANT.tag) ZH_HANT else EN
    }
}

data class SessionState(
    val sessionToken: String,
    val role: UserRole,
    val householdId: String,
    val householdCode: String? = null,
)

@Serializable
data class WeekTask(
    val id: String,
    val date: String,
    @SerialName("original_text") val originalText: String,
    @SerialName("text_zh_hant") val textZhHant: String? = null,
    @SerialName("text_en") val textEn: String? = null,
    @SerialName("translation_failed") val translationFailed: Boolean = false,
    val completed: Boolean = false,
    @SerialName("repeats_weekly") val repeatsWeekly: Boolean? = null,
    @SerialName("repeat_days") val repeatDays: List<Boolean>? = null,
    @SerialName("task_date") val taskDate: String? = null,
    @SerialName("sort_order") val sortOrder: Int = 0,
)

@Serializable
data class WeekMeal(
    val id: String,
    @SerialName("meal_date") val date: String,
    @SerialName("meal_slot") val slotWire: String,
    @SerialName("dish_original") val dishOriginal: String,
    @SerialName("dish_zh_hant") val dishZhHant: String? = null,
    @SerialName("dish_en") val dishEn: String? = null,
    @SerialName("notes_original") val notesOriginal: String = "",
    @SerialName("notes_zh_hant") val notesZhHant: String? = null,
    @SerialName("notes_en") val notesEn: String? = null,
    @SerialName("meal_time") val mealTime: String? = null,
    val cooked: Boolean = false,
    @SerialName("translation_failed") val translationFailed: Boolean = false,
    @SerialName("sort_order") val sortOrder: Int = 0,
) {
    val slot: MealSlot get() = MealSlot.fromWire(slotWire)
}

@Serializable
data class WeekNote(
    val id: String,
    @SerialName("note_date") val noteDate: String,
    @SerialName("task_id") val taskId: String? = null,
    @SerialName("meal_id") val mealId: String? = null,
    @SerialName("original_text") val originalText: String,
    @SerialName("text_zh_hant") val textZhHant: String? = null,
    @SerialName("text_en") val textEn: String? = null,
    @SerialName("translation_failed") val translationFailed: Boolean = false,
)

@Serializable
data class WeekResponse(
    @SerialName("week_plan_id") val weekPlanId: String,
    @SerialName("week_start") val weekStart: String,
    val role: String,
    @SerialName("household_code") val householdCode: String? = null,
    val tasks: List<WeekTask> = emptyList(),
    val meals: List<WeekMeal> = emptyList(),
    val notes: List<WeekNote> = emptyList(),
) {
    val userRole: UserRole
        get() = if (role == "helper") UserRole.HELPER else UserRole.EMPLOYER
}

@Serializable
data class CreateHouseholdResponse(
    @SerialName("session_token") val sessionToken: String,
    val role: String,
    @SerialName("household_id") val householdId: String,
    @SerialName("household_code") val householdCode: String? = null,
    @SerialName("helper_code") val helperCode: String,
)

@Serializable
data class JoinHouseholdResponse(
    @SerialName("session_token") val sessionToken: String,
    val role: String,
    @SerialName("household_id") val householdId: String,
    @SerialName("household_code") val householdCode: String? = null,
)

@Serializable
data class RotateHelperCodeResponse(
    @SerialName("helper_code") val helperCode: String,
)

@Serializable
data class SalaryReceipt(
    val id: String,
    val url: String,
    @SerialName("content_type") val contentType: String,
)

@Serializable
data class SalaryPayment(
    val id: String,
    @SerialName("pay_month") val payMonth: String,
    @SerialName("amount_hkd") val amountHkd: String,
    @SerialName("paid_on") val paidOn: String,
    val note: String = "",
    val receipts: List<SalaryReceipt> = emptyList(),
)

@Serializable
data class SalaryYearResponse(
    val year: Int,
    val payments: List<SalaryPayment> = emptyList(),
)

@Serializable
data class ApiErrorBody(
    val code: String,
    val message: String,
    @SerialName("correlation_id") val correlationId: String? = null,
)

sealed class ApiClientError(message: String) : Exception(message) {
    data object Offline : ApiClientError("offline")
    data object Unauthenticated : ApiClientError("unauthenticated")
    data class Server(val code: String, override val message: String) : ApiClientError(message)
    data object Decoding : ApiClientError("decoding")
    data object InvalidUrl : ApiClientError("invalid_url")
}

object WeekCalendar {
    private val formatter: DateTimeFormatter = DateTimeFormatter.ISO_LOCAL_DATE

    fun mondayStart(date: LocalDate = LocalDate.now()): String {
        val monday = date.with(DayOfWeek.MONDAY)
        return monday.format(formatter)
    }

    fun datesInWeek(weekStart: String): List<String> {
        val start = runCatching { LocalDate.parse(weekStart, formatter) }.getOrNull() ?: return emptyList()
        return (0..6).map { start.plusDays(it.toLong()).format(formatter) }
    }

    fun todayString(): String = LocalDate.now().format(formatter)

    fun weekdayIndexMonday0(isoDate: String): Int {
        val date = runCatching { LocalDate.parse(isoDate, formatter) }.getOrNull() ?: return 0
        return date.dayOfWeek.value - 1
    }

    fun progressLabel(isoDate: String, language: AppLanguage): String {
        val date = runCatching { LocalDate.parse(isoDate, formatter) }.getOrNull() ?: return isoDate
        val locale = if (language == AppLanguage.ZH_HANT) Locale.forLanguageTag("zh-Hant") else Locale.ENGLISH
        val pattern = if (language == AppLanguage.ZH_HANT) "EEEE M月d日" else "EEEE d MMM"
        return date.format(DateTimeFormatter.ofPattern(pattern, locale))
    }
}

object LocalizedContent {
    fun text(
        original: String,
        zhHant: String?,
        en: String?,
        failed: Boolean,
        language: AppLanguage,
    ): String {
        if (failed) return original
        return when (language) {
            AppLanguage.ZH_HANT -> zhHant?.takeIf { it.isNotEmpty() } ?: original
            AppLanguage.EN -> en?.takeIf { it.isNotEmpty() } ?: original
        }
    }
}

fun WeekTask.displayText(language: AppLanguage): String =
    LocalizedContent.text(originalText, textZhHant, textEn, translationFailed, language)

fun WeekMeal.displayDish(language: AppLanguage): String =
    LocalizedContent.text(dishOriginal, dishZhHant, dishEn, translationFailed, language)

fun WeekMeal.displayNotes(language: AppLanguage): String =
    LocalizedContent.text(notesOriginal, notesZhHant, notesEn, translationFailed, language)

fun WeekNote.displayText(language: AppLanguage): String =
    LocalizedContent.text(originalText, textZhHant, textEn, translationFailed, language)

fun roleFromWire(value: String): UserRole =
    if (value == "helper") UserRole.HELPER else UserRole.EMPLOYER
