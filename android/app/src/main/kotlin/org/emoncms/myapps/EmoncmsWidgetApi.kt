package org.emoncms.myapps

import org.json.JSONArray
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL

/**
 * Lightweight native HTTP client for Android home screen widgets so background
 * updates do not have to boot the Flutter engine.
 */
object EmoncmsWidgetApi {
    private const val CONNECT_TIMEOUT_MS = 8000
    private const val READ_TIMEOUT_MS = 10000
    private const val MAX_RESPONSE_BYTES = 2 * 1024 * 1024 // 2 MiB cap

    private fun getRaw(urlString: String, apiKey: String): String {
        val url = URL(urlString)
        val protocol = url.protocol.lowercase()
        if (protocol != "http" && protocol != "https") {
            throw IllegalArgumentException("Unsupported URL scheme")
        }
        val host = url.host.lowercase()
        if (protocol == "http" && (host == "emoncms.org" || host.endsWith(".emoncms.org"))) {
            throw IllegalStateException("HTTPS is required for emoncms.org")
        }

        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = CONNECT_TIMEOUT_MS
            readTimeout = READ_TIMEOUT_MS
            setRequestProperty("Accept", "application/json")
            setRequestProperty("Authorization", "Bearer ${apiKey.trim()}")
        }
        return try {
            val code = conn.responseCode
            if (code !in 200..299) {
                throw IllegalStateException("Server returned HTTP $code")
            }
            val declaredLength = conn.getHeaderField("Content-Length")?.toLongOrNull() ?: -1L
            if (declaredLength > MAX_RESPONSE_BYTES) {
                throw IllegalStateException("Server response too large")
            }
            conn.inputStream.use { stream ->
                val out = ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                var total = 0
                while (true) {
                    val read = stream.read(buffer)
                    if (read == -1) break
                    total += read
                    if (total > MAX_RESPONSE_BYTES) {
                        throw IllegalStateException("Server response too large")
                    }
                    out.write(buffer, 0, read)
                }
                out.toString(Charsets.UTF_8.name()).trim()
            }
        } finally {
            conn.disconnect()
        }
    }

    fun fetchFeeds(baseUrl: String, apiKey: String): List<WidgetFeed> {
        val cleanBase = baseUrl.trimEnd('/')
        val body = getRaw("$cleanBase/feed/list.json", apiKey)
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
        val idsParam = feedIds.joinToString(",")
        val body = getRaw("$cleanBase/feed/fetch.json?ids=$idsParam", apiKey)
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
