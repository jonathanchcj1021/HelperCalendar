package com.helpercalendar.app

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.util.UUID
import java.util.concurrent.TimeUnit

interface ConnectivityMonitoring {
    val isOnline: Boolean
    fun addObserver(handler: (Boolean) -> Unit): UUID
    fun removeObserver(id: UUID)
}

interface WeekApiClient {
    val isOffline: Boolean
    suspend fun getWeek(weekStart: String?): WeekResponse
    suspend fun mutatePlan(payload: JsonObject)
    fun subscribeToPlanChanges(onChange: () -> Unit)
    fun unsubscribeFromPlanChanges()
}

class NetworkMonitor(context: Context) : ConnectivityMonitoring {
    private val connectivity = context.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val lock = Any()
    private var online = currentlyOnline()
    private val observers = mutableMapOf<UUID, (Boolean) -> Unit>()

    override val isOnline: Boolean
        get() = synchronized(lock) { online }

    init {
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        connectivity.registerNetworkCallback(
            request,
            object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) = update(true)
                override fun onLost(network: Network) = update(currentlyOnline())
                override fun onUnavailable() = update(false)
            },
        )
    }

    override fun addObserver(handler: (Boolean) -> Unit): UUID {
        val id = UUID.randomUUID()
        synchronized(lock) { observers[id] = handler }
        return id
    }

    override fun removeObserver(id: UUID) {
        synchronized(lock) { observers.remove(id) }
    }

    private fun update(nextOnline: Boolean) {
        val handlers: List<(Boolean) -> Unit>
        synchronized(lock) {
            online = nextOnline
            handlers = observers.values.toList()
        }
        handlers.forEach { it(nextOnline) }
    }

    private fun currentlyOnline(): Boolean {
        val network = connectivity.activeNetwork ?: return false
        val caps = connectivity.getNetworkCapabilities(network) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }
}

object AppConfig {
    val supabaseUrl: String = BuildConfig.SUPABASE_URL.trimEnd('/')
    val supabaseAnonKey: String = BuildConfig.SUPABASE_ANON_KEY
    val functionsBaseUrl: String = "$supabaseUrl/functions/v1"
    val realtimeUrl: String
        get() {
            val ws = if (supabaseUrl.startsWith("http://")) {
                supabaseUrl.replaceFirst("http://", "ws://")
            } else {
                supabaseUrl.replaceFirst("https://", "wss://")
            }
            return "$ws/realtime/v1/websocket?apikey=$supabaseAnonKey&vsn=1.0.0"
        }
}

class ApiClient(
    private val sessionStore: SessionStore,
    private val cache: WeekCache,
    private val monitor: ConnectivityMonitoring,
    private val http: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .build(),
) : WeekApiClient {
    private val json = Json { ignoreUnknownKeys = true }
    private val mediaType = "application/json; charset=utf-8".toMediaType()
    private var webSocket: WebSocket? = null
    private var realtimeRef = 1

    override val isOffline: Boolean
        get() = !monitor.isOnline

    suspend fun createHousehold(pin: String): CreateHouseholdResponse =
        post("create-household", buildJsonObject { put("pin", pin) }, authorized = false)

    suspend fun joinHousehold(mode: UserRole, secret: String, householdId: String): JoinHouseholdResponse =
        post(
            "join-household",
            buildJsonObject {
                put("mode", if (mode == UserRole.HELPER) "helper" else "employer")
                put("secret", secret)
                put("household_id", householdId)
            },
            authorized = false,
        )

    suspend fun rotateHelperCode(): RotateHelperCodeResponse {
        refuseIfOffline()
        return post("rotate-helper-code", buildJsonObject { }, authorized = true)
    }

    suspend fun logout() {
        refuseIfOffline()
        withContext(Dispatchers.IO) {
            postRaw("logout", buildJsonObject { }, authorized = true)
        }
    }

    override suspend fun getWeek(weekStart: String?): WeekResponse = withContext(Dispatchers.IO) {
        val body = buildJsonObject {
            if (!weekStart.isNullOrBlank()) put("week_start", weekStart)
        }
        try {
            val raw = postRaw("get-week", body, authorized = true)
            cache.save(raw)
            json.decodeFromString<WeekResponse>(raw)
        } catch (error: Exception) {
            if (isOffline) {
                cache.loadWeek()?.let { return@withContext it }
            }
            throw error
        }
    }

    override suspend fun mutatePlan(payload: JsonObject) {
        refuseIfOffline()
        withContext(Dispatchers.IO) {
            postRaw("mutate-plan", payload, authorized = true)
        }
    }

    suspend fun getSalary(year: Int): SalaryYearResponse =
        post("get-salary", buildJsonObject { put("year", year) }, authorized = true)

    suspend fun mutateSalary(payload: JsonObject) {
        refuseIfOffline()
        withContext(Dispatchers.IO) {
            postRaw("mutate-salary", payload, authorized = true)
        }
    }

    suspend fun uploadSalaryReceipt(payMonth: String, bytes: ByteArray, contentType: String, fileName: String) {
        refuseIfOffline()
        withContext(Dispatchers.IO) {
            val body = MultipartBody.Builder()
                .setType(MultipartBody.FORM)
                .addFormDataPart("pay_month", payMonth)
                .addFormDataPart(
                    "file",
                    fileName,
                    bytes.toRequestBody(contentType.toMediaType()),
                )
                .build()
            val requestBuilder = Request.Builder()
                .url("${AppConfig.functionsBaseUrl}/upload-salary-receipt")
                .post(body)
                .header("X-Correlation-ID", UUID.randomUUID().toString())
                .header("apikey", AppConfig.supabaseAnonKey)
            val token = sessionStore.session.value?.sessionToken ?: throw ApiClientError.Unauthenticated
            requestBuilder.header("Authorization", "Bearer $token")
            http.newCall(requestBuilder.build()).execute().use { response ->
                val raw = response.body?.string().orEmpty()
                if (!response.isSuccessful) {
                    val parsed = runCatching { json.decodeFromString<ApiErrorBody>(raw) }.getOrNull()
                    if (parsed?.code == "UNAUTHENTICATED") throw ApiClientError.Unauthenticated
                    throw ApiClientError.Server(
                        code = parsed?.code ?: "HTTP_${response.code}",
                        message = parsed?.message ?: "Request failed",
                    )
                }
            }
        }
    }

    override fun subscribeToPlanChanges(onChange: () -> Unit) {
        unsubscribeFromPlanChanges()
        val request = Request.Builder().url(AppConfig.realtimeUrl).build()
        webSocket = http.newWebSocket(
            request,
            object : WebSocketListener() {
                override fun onOpen(webSocket: WebSocket, response: Response) {
                    sendRealtimeJoin(webSocket)
                }

                override fun onMessage(webSocket: WebSocket, text: String) {
                    if (text.contains("postgres_changes") || text.contains("INSERT") ||
                        text.contains("UPDATE") || text.contains("DELETE")
                    ) {
                        onChange()
                    }
                }
            },
        )
    }

    override fun unsubscribeFromPlanChanges() {
        webSocket?.close(1000, "bye")
        webSocket = null
    }

    private fun refuseIfOffline() {
        if (isOffline) throw ApiClientError.Offline
    }

    private suspend inline fun <reified T> post(path: String, body: JsonObject, authorized: Boolean): T {
        val raw = withContext(Dispatchers.IO) { postRaw(path, body, authorized) }
        return try {
            json.decodeFromString(raw)
        } catch (_: Exception) {
            throw ApiClientError.Decoding
        }
    }

    private fun postRaw(path: String, body: JsonObject, authorized: Boolean): String {
        val requestBuilder = Request.Builder()
            .url("${AppConfig.functionsBaseUrl}/$path")
            .post(body.toString().toRequestBody(mediaType))
            .header("Content-Type", "application/json")
            .header("X-Correlation-ID", UUID.randomUUID().toString())
            .header("apikey", AppConfig.supabaseAnonKey)
        if (authorized) {
            val token = sessionStore.session.value?.sessionToken ?: throw ApiClientError.Unauthenticated
            requestBuilder.header("Authorization", "Bearer $token")
        } else {
            requestBuilder.header("Authorization", "Bearer ${AppConfig.supabaseAnonKey}")
        }
        http.newCall(requestBuilder.build()).execute().use { response ->
            val raw = response.body?.string().orEmpty()
            if (!response.isSuccessful) {
                val parsed = runCatching { json.decodeFromString<ApiErrorBody>(raw) }.getOrNull()
                if (parsed?.code == "UNAUTHENTICATED") throw ApiClientError.Unauthenticated
                throw ApiClientError.Server(
                    code = parsed?.code ?: "HTTP_${response.code}",
                    message = parsed?.message ?: "Request failed",
                )
            }
            return raw
        }
    }

    private fun sendRealtimeJoin(socket: WebSocket) {
        realtimeRef += 1
        val payload = """
            {
              "topic": "realtime:public",
              "event": "phx_join",
              "payload": {
                "config": {
                  "postgres_changes": [
                    {"event": "*", "schema": "public", "table": "tasks"},
                    {"event": "*", "schema": "public", "table": "task_completions"},
                    {"event": "*", "schema": "public", "table": "meals"},
                    {"event": "*", "schema": "public", "table": "notes"}
                  ]
                }
              },
              "ref": "$realtimeRef"
            }
        """.trimIndent()
        socket.send(payload)
    }
}
