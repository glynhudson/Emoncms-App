package org.emoncms.myapps

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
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
    val baseUrl: String,
    val apiKey: String,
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
    val baseUrl: String,
    val apiKey: String,
    val title: String,
    val feeds: List<WidgetFeed>,
    val lastUpdatedMs: Long = 0L,
)

/**
 * Shared storage for Emoncms Android home screen widgets.
 * Reads configured Emoncms accounts directly from Flutter's SharedPreferences
 * so users never have to sign in twice.
 */
object EmoncmsWidgetStore {
    private const val FLUTTER_PREFS = "FlutterSharedPreferences"
    private const val FLUTTER_ACCOUNTS_KEY = "flutter.emoncms_v3_accounts"
    private const val WIDGET_PREFS = "emoncms_home_widgets"

    fun loadFlutterAccounts(context: Context): List<WidgetAccount> {
        val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val raw = prefs.getString(FLUTTER_ACCOUNTS_KEY, null) ?: return emptyList()
        if (raw.isBlank()) return emptyList()

        return try {
            val arr = JSONArray(raw)
            val list = mutableListOf<WidgetAccount>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val host = obj.optString("host", "").trim()
                val apiKey = obj.optString("apiKey", "").trim()
                if (host.isEmpty() || apiKey.isEmpty()) continue
                list.add(
                    WidgetAccount(
                        id = obj.optString("id", "$i"),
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
     * Resolves the latest baseUrl/apiKey for [accountId] from Flutter prefs if available,
     * falling back to the widget's saved credentials snapshot.
     */
    fun resolveCredentials(
        context: Context,
        accountId: String,
        fallbackBaseUrl: String,
        fallbackApiKey: String,
    ): Pair<String, String> {
        val live = loadFlutterAccounts(context).firstOrNull { it.id == accountId }
        return if (live != null) {
            live.baseUrl to live.apiKey
        } else {
            fallbackBaseUrl to fallbackApiKey
        }
    }

    fun saveSingleConfig(context: Context, config: SingleFeedWidgetConfig) {
        val obj = JSONObject().apply {
            put("accountId", config.accountId)
            put("accountName", config.accountName)
            put("baseUrl", config.baseUrl)
            put("apiKey", config.apiKey)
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
            .apply()
    }

    fun loadSingleConfig(context: Context, appWidgetId: Int): SingleFeedWidgetConfig? {
        val raw = context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
            .getString("single_$appWidgetId", null) ?: return null
        return try {
            val obj = JSONObject(raw)
            SingleFeedWidgetConfig(
                appWidgetId = appWidgetId,
                accountId = obj.optString("accountId", ""),
                accountName = obj.optString("accountName", "Emoncms"),
                baseUrl = obj.optString("baseUrl", ""),
                apiKey = obj.optString("apiKey", ""),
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
            put("baseUrl", config.baseUrl)
            put("apiKey", config.apiKey)
            put("title", config.title)
            put("feeds", feedsArr)
            put("lastUpdatedMs", config.lastUpdatedMs)
        }
        context.getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString("multi_${config.appWidgetId}", obj.toString())
            .apply()
    }

    fun loadMultiConfig(context: Context, appWidgetId: Int): MultiFeedWidgetConfig? {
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
                baseUrl = obj.optString("baseUrl", ""),
                apiKey = obj.optString("apiKey", ""),
                title = obj.optString("title", "Emoncms"),
                feeds = feeds,
                lastUpdatedMs = obj.optLong("lastUpdatedMs", 0L),
            )
        } catch (_: Exception) {
            null
        }
    }

    fun deleteMultiConfig(context: Context, appWidgetId: Int) {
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
