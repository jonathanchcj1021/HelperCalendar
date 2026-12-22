package com.helpercalendar.app

import android.content.Context
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import com.helpercalendar.app.ui.RootScreen
import com.helpercalendar.app.ui.theme.HelperCalendarTheme

object AppServices {
    lateinit var sessionStore: SessionStore
        private set
    lateinit var weekCache: WeekCache
        private set
    lateinit var networkMonitor: NetworkMonitor
        private set
    lateinit var api: ApiClient
        private set

    val isReady: Boolean
        get() = ::api.isInitialized

    fun init(context: Context) {
        if (isReady) return
        val app = context.applicationContext
        sessionStore = SessionStore(app)
        weekCache = WeekCache(app)
        networkMonitor = NetworkMonitor(app)
        api = ApiClient(sessionStore, weekCache, networkMonitor)
    }
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AppServices.init(applicationContext)
        enableEdgeToEdge()
        setContent {
            HelperCalendarTheme {
                RootScreen()
            }
        }
    }
}
