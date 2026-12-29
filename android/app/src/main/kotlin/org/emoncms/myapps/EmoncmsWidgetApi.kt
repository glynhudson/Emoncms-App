package org.emoncms.myapps

import org.json.JSONArray
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * Lightweight native HTTP client for Android home screen widgets so background
 * updates do not have to boot the Flutter engine.
 */
object EmoncmsWidgetApi {
    private const val CONNECT_TIMEOUT_MS = 8000
    private const val READ_TIMEOUT_MS = 10000

    private fun getRaw(urlString: String): String {
        val conn = (URL(urlString).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = CONNECT_TIMEOUT_MS
            readTimeout = READ_TIMEOUT_MS
            setRequestProperty("Accept", "application/json")
        }
        return try {
            val code = conn.responseCode
            if (code !in 200..299) {
                throw IllegalStateException("HTTP $code")
            }
            BufferedReader(InputStreamReader(conn.inputStream)).use { reader ->
                reader.readText().trim()
            }
        } finally {
            conn.disconnect()
        }
    }

    fun fetchFeeds(baseUrl: String, apiKey: String): List<WidgetFeed> {
        val cleanBase = baseUrl.trimEnd('/')
        val encodedKey = URLEncoder.encode(apiKey.trim(), "UTF-8")
        val body = getRaw("$cleanBase/feed/list.json?apikey=$encodedKey")
        val arr = JSONArray(body)
        val feeds = mutableListOf<WidgetFeed>()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val id = obj.optString("id", "0").toIntOrNull() ?: continue
            if (id <= 0) continue
            val rawVal = obj.optString("value", "")
            val parsedVal = if (rawVal.isBlank() || rawVal == "null") null else rawVal.toDoubleOrNull()
            feeds.add(
                WidgetFeed(
                    id = id,
                    name = obj.optString("name", "Feed #$id").ifBlank { "Feed #$id" },
                    tag = obj.optString("tag", ""),
                    unit = obj.optString("unit", ""),
                    value = parsedVal,
                )
            )
        }
        return feeds.sortedWith(compareBy({ it.tag.lowercase() }, { it.name.lowercase() }))
    }

    fun fetchLatestValues(baseUrl: String, apiKey: String, feedIds: List<Int>): Map<Int, Double?> {
        if (feedIds.isEmpty()) return emptyMap()
        val cleanBase = baseUrl.trimEnd('/')
        val encodedKey = URLEncoder.encode(apiKey.trim(), "UTF-8")
        val idsParam = feedIds.joinToString(",")
        val body = getRaw("$cleanBase/feed/fetch.json?ids=$idsParam&apikey=$encodedKey")
        val arr = JSONArray(body)
        val result = mutableMapOf<Int, Double?>()
        for (i in feedIds.indices) {
            if (i >= arr.length()) break
            val raw = arr.opt(i)
            val parsed = when (raw) {
                is Number -> raw.toDouble()
                is String -> raw.toDoubleOrNull()
                else -> null
            }
            result[feedIds[i]] = if (parsed != null && parsed.isFinite()) parsed else null
        }
        return result
    }
}
