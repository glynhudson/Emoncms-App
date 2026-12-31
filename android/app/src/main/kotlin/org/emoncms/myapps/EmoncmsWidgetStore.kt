package org.emoncms.myapps

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.abs

data class WidgetAccount(
    val id: String,
    val name: String,
    val host: String,
    val apiKey: String,
    val useSsl: Boolean,
) {
    val normalizedHost: String
        get() = host.trim()
            .replace(Regex("^https?://", RegexOption.IGNORE_CASE), "")
            .trimEnd('/')

    val baseUrl: String
        get() = "${if (useSsl) "https" else "http"}://$normalizedHost"
}

data class WidgetFeed(
    val id: Int,
    val name: String,
    val tag: String = "",
    val unit: String = "",
    val value: Double? = null,
)

data class SingleFeedWidgetConfig(
    val appWidgetId: Int,
    val accountId: String,
    val accountName: String,
    val feedId: Int,
    val feedName: String,
    val feedUnit: String,
    val label: String,
    val lastValue: Double? = null,
    val lastUpdatedMs: Long = 0L,
)

data class MultiFeedWidgetConfig(
    val appWidgetId: Int,
    val accountId: String,
    val accountName: String,
    val title: String,
    val feeds: List<WidgetFeed>,
    val lastUpdatedMs: Long = 0L,
)

/**
 * Shared storage for Emoncms Android home screen widgets.
 * Reads account metadata from Flutter's SharedPreferences and decrypts API keys
 * from Android Keystore-backed [EmoncmsSecureStore] without duplicating secrets
 * into widget preferences.
 */
object EmoncmsWidgetStore {
    private const val FLUTTER_PREFS = "FlutterSharedPreferences"
    private const val FLUTTER_ACCOUNTS_KEY = "flutter.emoncms_v3_accounts"
    private const val WIDGET_PREFS = "emoncms_home_widgets"
    private const val LEGACY_SCRUBBED_KEY = "legacy_credentials_scrubbed_v1"

    private val stateLock = Any()
    private val accountGenerations = mutableMapOf<String, Long>()
    private val widgetLocks = ConcurrentHashMap<Int, Any>()

    val refreshExecutor: ExecutorService = Executors.newFixedThreadPool(3)
    private val broadcastFinisher: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor()

    fun widgetLock(appWidgetId: Int): Any {
        widgetLocks[appWidgetId]?.let { return it }
        val candidate = Any()
        return widgetLocks.putIfAbsent(appWidgetId, candidate) ?: candidate
    }

    /**
     * Runs [tasks] in parallel on [refreshExecutor] and finishes [pendingResult]
     * as soon as all tasks complete (or after [timeoutSeconds], whichever comes first),
     * without blocking any worker thread in [refreshExecutor].
     */
    fun runWithPendingResult(
        pendingResult: BroadcastReceiver.PendingResult,
        tasks: List<() -> Unit>,
        timeoutSeconds: Long = 9L,
    ) {
        if (tasks.isEmpty()) {
            pendingResult.finish()
            return
        }
        val finished = AtomicBoolean(false)
        val finishOnce = {
            if (finished.compareAndSet(false, true)) {
                pendingResult.finish()
            }
        }
        val remaining = AtomicInteger(tasks.size)
        val timeoutTask = broadcastFinisher.schedule(
            { finishOnce() },
            timeoutSeconds,
            TimeUnit.SECONDS,
        )
        for (task in tasks) {
            refreshExecutor.execute {
                try {
                    task()
                } finally {
                    if (remaining.decrementAndGet() == 0) {
                        timeoutTask.cancel(false)
                        finishOnce()
                    }
                }
            }
        }
    }

    fun currentAccountGeneration(accountId: String): Long =
        synchronized(stateLock) { accountGenerations[accountId] ?: 0L }

    /**
     * Local idempotent migration that removes legacy plaintext `apiKey` and `baseUrl`
     * fields from all stored single/multi widget JSON entries without waiting for network refreshes.
     */
    fun scrubLegacyWidgetCredentials(context: Context): Boolean = synchronized(stateLock) {
        val prefs = context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
        if (prefs.getBoolean(LEGACY_SCRUBBED_KEY, false)) {
            return@synchronized true
        }
        return@synchronized try {
            val editor = prefs.edit()
            for ((key, value) in prefs.all) {
                if ((key.startsWith("single_") || key.startsWith("multi_")) && value is String) {
                    val obj = try {
                        JSONObject(value)
                    } catch (_: Exception) {
                        continue
                    }
                    var modified = false
                    if (obj.has("apiKey")) {
                        obj.remove("apiKey")
                        modified = true
                    }
                    if (obj.has("baseUrl")) {
                        obj.remove("baseUrl")
                        modified = true
                    }
                    if (modified) {
                        editor.putString(key, obj.toString())
                    }
                }
            }
            editor.putBoolean(LEGACY_SCRUBBED_KEY, true)
            editor.commit()
        } catch (_: Exception) {
            false
        }
    }

    fun loadFlutterAccounts(context: Context): List<WidgetAccount> {
        scrubLegacyWidgetCredentials(context)
        val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val raw = prefs.getString(FLUTTER_ACCOUNTS_KEY, null) ?: return emptyList()
        if (raw.isBlank()) return emptyList()

        val secureCredentials = EmoncmsSecureStore.readAllCredentials(context)

        return try {
            val arr = JSONArray(raw)
            val list = mutableListOf<WidgetAccount>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optString("id", "$i")
                val host = obj.optString("host", "").trim()
                val secureKey = secureCredentials[id]?.get("apiKey")?.trim().orEmpty()
                val apiKey = secureKey.ifEmpty { obj.optString("apiKey", "").trim() }
                if (host.isEmpty() || apiKey.isEmpty()) continue
                list.add(
                    WidgetAccount(
                        id = id,
                        name = obj.optString("name", "Emoncms").ifBlank { "Emoncms" },
                        host = host,
                        apiKey = apiKey,
                        useSsl = obj.optBoolean("useSsl", true),
                    )
                )
            }
            list
        } catch (_: Exception) {
            emptyList()
        }
    }

    /**
     * Resolves live (baseUrl, apiKey) strictly from the active encrypted account store.
     * Returns `null` if the account has been deleted so widgets stop polling immediately.
     */
    fun resolveCredentials(
        context: Context,
        accountId: String,
    ): Pair<String, String>? {
        val live = loadFlutterAccounts(context).firstOrNull { it.id == accountId } ?: return null
        if (live.baseUrl.isBlank() || live.apiKey.isBlank()) return null
        return live.baseUrl to live.apiKey
    }

    /**
     * Executes [onValid] only if [accountId] has not been invalidated since [expectedGeneration]
     * and still exists in the live encrypted credential store. Prevents in-flight refreshes
     * (on both success and error paths) from overwriting cleared deleted-account state.
     */
    fun commitWidgetUpdateIfValid(
        context: Context,
        accountId: String,
        expectedGeneration: Long,
        onValid: () -> Unit,
    ): Boolean = synchronized(stateLock) {
        val currentGen = accountGenerations[accountId] ?: 0L
        if (currentGen != expectedGeneration) return@synchronized false
        if (resolveCredentials(context, accountId) == null) return@synchronized false
        onValid()
        true
    }

    /**
     * Clears cached values and legacy credentials from any widget bound to a deleted [accountId],
     * advancing its invalidation generation so in-flight refreshes cannot restore stale data.
     */
    fun clearWidgetsForAccount(context: Context, accountId: String) = synchronized(stateLock) {
        accountGenerations[accountId] = (accountGenerations[accountId] ?: 0L) + 1L
        val manager = AppWidgetManager.getInstance(context)

        val singleIds = manager.getAppWidgetIds(
            ComponentName(context, SingleFeedWidgetProvider::class.java)
        )
        for (id in singleIds) {
            val existing = loadSingleConfig(context, id) ?: continue
            if (existing.accountId == accountId) {
                val cleared = existing.copy(lastValue = null, lastUpdatedMs = 0L)
                saveSingleConfig(context, cleared)
                SingleFeedWidgetProvider.updateWidgetViews(
                    context,
                    manager,
                    id,
                    cleared,
                    statusOverride = "Account removed",
                )
            }
        }

        val multiIds = manager.getAppWidgetIds(
            ComponentName(context, MultiFeedWidgetProvider::class.java)
        )
        for (id in multiIds) {
            val existing = loadMultiConfig(context, id) ?: continue
            if (existing.accountId == accountId) {
                val cleared = existing.copy(
                    feeds = existing.feeds.map { it.copy(value = null) },
                    lastUpdatedMs = 0L,
                )
                saveMultiConfig(context, cleared)
                MultiFeedWidgetProvider.updateWidgetViews(
                    context,
                    manager,
                    id,
                    cleared,
                    statusOverride = "Account removed",
                )
            }
        }
    }

    /**
     * Immediately applies live feed values already fetched by the Flutter app to all
     * home screen widgets bound to [accountId], updating timestamps, re-binding refresh
     * PendingIntents, and clearing any stale Offline status without an extra HTTP round-trip.
     */
    fun applyLiveValuesForAccount(
        context: Context,
        accountId: String,
        feedValues: Map<Int, Double>,
    ) = synchronized(stateLock) {
        if (accountId.isBlank() || feedValues.isEmpty()) return@synchronized
        if (resolveCredentials(context, accountId) == null) return@synchronized

        val manager = AppWidgetManager.getInstance(context)
        val now = System.currentTimeMillis()

        val singleIds = manager.getAppWidgetIds(
            ComponentName(context, SingleFeedWidgetProvider::class.java)
        )
        for (id in singleIds) {
            val existing = loadSingleConfig(context, id) ?: continue
            if (existing.accountId != accountId) continue
            val newVal = feedValues[existing.feedId] ?: continue
            if (!newVal.isFinite()) continue
            val updated = existing.copy(
                lastValue = newVal,
                lastUpdatedMs = now,
            )
            saveSingleConfig(context, updated)
            SingleFeedWidgetProvider.updateWidgetViews(context, manager, id, updated)
        }

        val multiIds = manager.getAppWidgetIds(
            ComponentName(context, MultiFeedWidgetProvider::class.java)
        )
        for (id in multiIds) {
            val existing = loadMultiConfig(context, id) ?: continue
            if (existing.accountId != accountId) continue
            var anyMatched = false
            val updatedFeeds = existing.feeds.map { feed ->
                val newVal = feedValues[feed.id]
                if (newVal != null && newVal.isFinite()) {
                    anyMatched = true
                    feed.copy(value = newVal)
                } else {
                    feed
                }
            }
            if (!anyMatched) continue
            val updated = existing.copy(
                feeds = updatedFeeds,
                lastUpdatedMs = now,
            )
            saveMultiConfig(context, updated)
            MultiFeedWidgetProvider.updateWidgetViews(context, manager, id, updated)
        }
    }

    /**
     * Re-binds RemoteViews and refresh PendingIntents for all placed widgets using stored
     * state so widgets upgraded from older app versions immediately get working refresh taps.
     */
    fun rebindAllWidgets(context: Context) = synchronized(stateLock) {
        val manager = AppWidgetManager.getInstance(context)

        val singleIds = manager.getAppWidgetIds(
            ComponentName(context, SingleFeedWidgetProvider::class.java)
        )
        for (id in singleIds) {
            val existing = loadSingleConfig(context, id) ?: continue
            if (resolveCredentials(context, existing.accountId) == null) {
                val cleared = existing.copy(lastValue = null, lastUpdatedMs = 0L)
                saveSingleConfig(context, cleared)
                SingleFeedWidgetProvider.updateWidgetViews(
                    context,
                    manager,
                    id,
                    cleared,
                    statusOverride = "Account removed",
                )
            } else {
                SingleFeedWidgetProvider.updateWidgetViews(context, manager, id, existing)
            }
        }

        val multiIds = manager.getAppWidgetIds(
            ComponentName(context, MultiFeedWidgetProvider::class.java)
        )
        for (id in multiIds) {
            val existing = loadMultiConfig(context, id) ?: continue
            if (resolveCredentials(context, existing.accountId) == null) {
                val cleared = existing.copy(
                    feeds = existing.feeds.map { it.copy(value = null) },
                    lastUpdatedMs = 0L,
                )
                saveMultiConfig(context, cleared)
                MultiFeedWidgetProvider.updateWidgetViews(
                    context,
                    manager,
                    id,
                    cleared,
                    statusOverride = "Account removed",
                )
            } else {
                MultiFeedWidgetProvider.updateWidgetViews(context, manager, id, existing)
            }
        }
    }

    fun saveSingleConfig(context: Context, config: SingleFeedWidgetConfig) {
        val obj = JSONObject().apply {
            put("accountId", config.accountId)
            put("accountName", config.accountName)
            put("feedId", config.feedId)
            put("feedName", config.feedName)
            put("feedUnit", config.feedUnit)
            put("label", config.label)
            if (config.lastValue != null && config.lastValue.isFinite()) {
                put("lastValue", config.lastValue)
            }
            put("lastUpdatedMs", config.lastUpdatedMs)
        }
        context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString("single_${config.appWidgetId}", obj.toString())
            .commit()
    }

    fun loadSingleConfig(context: Context, appWidgetId: Int): SingleFeedWidgetConfig? {
        scrubLegacyWidgetCredentials(context)
        val raw = context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
            .getString("single_$appWidgetId", null) ?: return null
        return try {
            val obj = JSONObject(raw)
            SingleFeedWidgetConfig(
                appWidgetId = appWidgetId,
                accountId = obj.optString("accountId", ""),
                accountName = obj.optString("accountName", "Emoncms"),
                feedId = obj.optInt("feedId", 0),
                feedName = obj.optString("feedName", "Feed"),
                feedUnit = obj.optString("feedUnit", ""),
                label = obj.optString("label", obj.optString("feedName", "Feed")),
                lastValue = if (obj.has("lastValue") && !obj.isNull("lastValue")) {
                    obj.optDouble("lastValue")
                } else {
                    null
                },
                lastUpdatedMs = obj.optLong("lastUpdatedMs", 0L),
            )
        } catch (_: Exception) {
            null
        }
    }

    fun deleteSingleConfig(context: Context, appWidgetId: Int) {
        widgetLocks.remove(appWidgetId)
        context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove("single_$appWidgetId")
            .apply()
    }

    fun saveMultiConfig(context: Context, config: MultiFeedWidgetConfig) {
        val feedsArr = JSONArray()
        for (feed in config.feeds) {
            feedsArr.put(
                JSONObject().apply {
                    put("id", feed.id)
                    put("name", feed.name)
                    put("tag", feed.tag)
                    put("unit", feed.unit)
                    if (feed.value != null && feed.value.isFinite()) {
                        put("value", feed.value)
                    }
                }
            )
        }
        val obj = JSONObject().apply {
            put("accountId", config.accountId)
            put("accountName", config.accountName)
            put("title", config.title)
            put("feeds", feedsArr)
            put("lastUpdatedMs", config.lastUpdatedMs)
        }
        context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString("multi_${config.appWidgetId}", obj.toString())
            .commit()
    }

    fun loadMultiConfig(context: Context, appWidgetId: Int): MultiFeedWidgetConfig? {
        scrubLegacyWidgetCredentials(context)
        val raw = context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
            .getString("multi_$appWidgetId", null) ?: return null
        return try {
            val obj = JSONObject(raw)
            val feedsArr = obj.optJSONArray("feeds") ?: JSONArray()
            val feeds = mutableListOf<WidgetFeed>()
            for (i in 0 until feedsArr.length()) {
                val f = feedsArr.optJSONObject(i) ?: continue
                feeds.add(
                    WidgetFeed(
                        id = f.optInt("id", 0),
                        name = f.optString("name", "Feed"),
                        tag = f.optString("tag", ""),
                        unit = f.optString("unit", ""),
                        value = if (f.has("value") && !f.isNull("value")) {
                            f.optDouble("value")
                        } else {
                            null
                        },
                    )
                )
            }
            MultiFeedWidgetConfig(
                appWidgetId = appWidgetId,
                accountId = obj.optString("accountId", ""),
                accountName = obj.optString("accountName", "Emoncms"),
                title = obj.optString("title", "Emoncms"),
                feeds = feeds,
                lastUpdatedMs = obj.optLong("lastUpdatedMs", 0L),
            )
        } catch (_: Exception) {
            null
        }
    }

    fun deleteMultiConfig(context: Context, appWidgetId: Int) {
        widgetLocks.remove(appWidgetId)
        context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove("multi_$appWidgetId")
            .apply()
    }

    fun formatValue(value: Double?, unit: String): String {
        if (value == null || !value.isFinite()) return "--"
        val formatted = when {
            abs(value) >= 100.0 -> String.format(Locale.US, "%.0f", value)
            abs(value) >= 10.0 -> String.format(Locale.US, "%.1f", value)
            else -> String.format(Locale.US, "%.2f", value)
        }
        val cleanUnit = unit.trim()
        return if (cleanUnit.isEmpty()) formatted else "$formatted $cleanUnit"
    }

    fun formatUpdatedTime(timestampMs: Long): String {
        if (timestampMs <= 0L) return "Tap refresh"
        return SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(timestampMs))
    }
}
