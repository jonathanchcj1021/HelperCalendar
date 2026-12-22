package com.helpercalendar.app

import android.content.Context
import kotlinx.serialization.json.Json
import java.io.File

interface WeekCaching {
    fun loadWeek(): WeekResponse?
}

class WeekCache(context: Context) : WeekCaching {
    private val file = File(context.applicationContext.filesDir, "last-week.json")
    private val json = Json { ignoreUnknownKeys = true }
    private val lock = Any()

    fun save(raw: String) {
        synchronized(lock) {
            file.writeText(raw)
        }
    }

    fun load(): String? = synchronized(lock) {
        if (file.exists()) file.readText() else null
    }

    override fun loadWeek(): WeekResponse? {
        val raw = load() ?: return null
        return runCatching { json.decodeFromString<WeekResponse>(raw) }.getOrNull()
    }

    fun clear() {
        synchronized(lock) {
            if (file.exists()) file.delete()
        }
    }
}
