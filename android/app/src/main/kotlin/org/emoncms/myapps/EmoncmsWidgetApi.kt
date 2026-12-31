package org.emoncms.myapps

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.ConnectException
import java.net.HttpURLConnection
import java.net.NoRouteToHostException
import java.net.SocketException
import java.net.SocketTimeoutException
import java.net.URL
import java.net.URLEncoder
import java.net.UnknownHostException
import javax.net.ssl.SSLException

class WidgetApiException(
    val shortStatus: String,
    message: String,
    val httpCode: Int? = null,
) : Exception(message)

/**
 * Lightweight native HTTP client for Android home screen widgets so background
 * updates do not have to boot the Flutter engine.
 *
 * Uses `Authorization: Bearer` first and falls back to Emoncms's recommended
 * `POST` form body `apikey=...` (never placing credentials in URL query strings)
 * so servers or reverse proxies that strip `Authorization` headers still work.
 */
object EmoncmsWidgetApi {
    private const val CONNECT_TIMEOUT_MS = 6000
    private const val READ_TIMEOUT_MS = 6000
    private const val MAX_RESPONSE_BYTES = 2 * 1024 * 1024 // 2 MiB cap
    private const val MAX_REDIRECTS = 3

    fun classifyError(e: Throwable): String = when (e) {
        is WidgetApiException -> e.shortStatus
        is SocketTimeoutException -> "Timeout"
        is SSLException -> "SSL error"
        is UnknownHostException,
        is ConnectException,
        is NoRouteToHostException,
        is SocketException -> "Offline"
        is JSONException -> "Sync error"
        is IOException -> "Offline"
        else -> "Sync error"
    }

    private fun validateUrl(url: URL) {
        val protocol = url.protocol.lowercase()
        if (protocol != "http" && protocol != "https") {
            throw WidgetApiException("Sync error", "Unsupported URL scheme")
        }
        val host = url.host.lowercase()
        if (protocol == "http" && (host == "emoncms.org" || host.endsWith(".emoncms.org"))) {
            throw WidgetApiException("HTTPS req.", "HTTPS is required for emoncms.org")
        }
    }

    private fun executeRequest(
        urlString: String,
        apiKey: String,
        usePostBodyAuth: Boolean,
    ): String {
        var currentUrl = URL(urlString)
        validateUrl(currentUrl)
        val cleanKey = apiKey.trim()

        for (hop in 0..MAX_REDIRECTS) {
            val conn = (currentUrl.openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                requestMethod = if (usePostBodyAuth) "POST" else "GET"
                connectTimeout = CONNECT_TIMEOUT_MS
                readTimeout = READ_TIMEOUT_MS
                setRequestProperty("Accept", "application/json")
                setRequestProperty("Authorization", "Bearer $cleanKey")
                if (usePostBodyAuth) {
                    doOutput = true
                    setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                }
            }
            try {
                if (usePostBodyAuth) {
                    val bodyBytes = "apikey=${URLEncoder.encode(cleanKey, "UTF-8")}"
                        .toByteArray(Charsets.UTF_8)
                    conn.setFixedLengthStreamingMode(bodyBytes.size)
                    conn.outputStream.use { it.write(bodyBytes) }
                }

                val code = conn.responseCode
                if (code == HttpURLConnection.HTTP_MOVED_PERM ||
                    code == HttpURLConnection.HTTP_MOVED_TEMP ||
                    code == HttpURLConnection.HTTP_SEE_OTHER ||
                    code == 307 ||
                    code == 308
                ) {
                    val location = conn.getHeaderField("Location")?.trim().orEmpty()
                    if (location.isEmpty() || hop == MAX_REDIRECTS) {
                        throw WidgetApiException("HTTP $code", "Server returned HTTP $code", code)
                    }
                    val nextUrl = URL(currentUrl, location)
                    validateUrl(nextUrl)
                    // Never downgrade HTTPS -> HTTP or forward credentials to a different host or port.
                    if (currentUrl.protocol.equals("https", ignoreCase = true) &&
                        !nextUrl.protocol.equals("https", ignoreCase = true)
                    ) {
                        throw WidgetApiException("SSL error", "Blocked HTTPS downgrade redirect", code)
                    }
                    fun effectivePort(u: URL): Int = when {
                        u.port != -1 -> u.port
                        u.protocol.equals("https", ignoreCase = true) -> 443
                        else -> 80
                    }
                    val sameProtocolAndPort =
                        nextUrl.protocol.equals(currentUrl.protocol, ignoreCase = true) &&
                            effectivePort(nextUrl) == effectivePort(currentUrl)
                    val standardHttpsUpgrade =
                        currentUrl.protocol.equals("http", ignoreCase = true) &&
                            nextUrl.protocol.equals("https", ignoreCase = true) &&
                            effectivePort(currentUrl) == 80 &&
                            effectivePort(nextUrl) == 443
                    if (!nextUrl.host.equals(currentUrl.host, ignoreCase = true) ||
                        (!sameProtocolAndPort && !standardHttpsUpgrade)
                    ) {
                        throw WidgetApiException("Sync error", "Blocked redirect to different origin", code)
                    }
                    currentUrl = nextUrl
                    continue
                }

                if (code == HttpURLConnection.HTTP_UNAUTHORIZED ||
                    code == HttpURLConnection.HTTP_FORBIDDEN
                ) {
                    throw WidgetApiException("Auth error", "Server returned HTTP $code", code)
                }
                if (code !in 200..299) {
                    throw WidgetApiException("HTTP $code", "Server returned HTTP $code", code)
                }

                val declaredLength = conn.getHeaderField("Content-Length")?.toLongOrNull() ?: -1L
                if (declaredLength > MAX_RESPONSE_BYTES) {
                    throw WidgetApiException("Sync error", "Server response too large")
                }

                return conn.inputStream.use { stream ->
                    val out = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    var total = 0
                    while (true) {
                        val read = stream.read(buffer)
                        if (read == -1) break
                        total += read
                        if (total > MAX_RESPONSE_BYTES) {
                            throw WidgetApiException("Sync error", "Server response too large")
                        }
                        out.write(buffer, 0, read)
                    }
                    out.toString(Charsets.UTF_8.name()).trim()
                }
            } finally {
                conn.disconnect()
            }
        }
        throw WidgetApiException("Sync error", "Too many redirects")
    }

    private fun looksUnauthorizedBody(body: String): Boolean {
        val trimmed = body.trim()
        if (trimmed.isEmpty() || trimmed.equals("false", ignoreCase = true)) {
            return true
        }
        if (trimmed.startsWith("{")) {
            val obj = try {
                JSONObject(trimmed)
            } catch (_: Exception) {
                return false
            }
            if (obj.has("success") && !obj.optBoolean("success", true)) {
                return true
            }
        }
        return false
    }

    private fun requestJsonWithAuthFallback(
        urlString: String,
        apiKey: String,
        validateBody: (String) -> Boolean = { !looksUnauthorizedBody(it) },
    ): String {
        val firstError: Exception? = try {
            val body = executeRequest(urlString, apiKey, usePostBodyAuth = false)
            if (validateBody(body)) {
                return body
            }
            null
        } catch (e: WidgetApiException) {
            if (e.httpCode == HttpURLConnection.HTTP_UNAUTHORIZED ||
                e.httpCode == HttpURLConnection.HTTP_FORBIDDEN
            ) {
                e
            } else {
                throw e
            }
        }

        // Retry with Emoncms's recommended POST body `apikey=...` for servers/proxies
        // that strip the Authorization header.
        return try {
            val retryBody = executeRequest(urlString, apiKey, usePostBodyAuth = true)
            if (!validateBody(retryBody)) {
                throw WidgetApiException("Auth error", "Server rejected API key")
            }
            retryBody
        } catch (retryError: Exception) {
            throw (firstError ?: retryError)
        }
    }

    fun fetchFeeds(baseUrl: String, apiKey: String): List<WidgetFeed> {
        val cleanBase = baseUrl.trimEnd('/')
        val body = requestJsonWithAuthFallback(
            urlString = "$cleanBase/feed/list.json",
            apiKey = apiKey,
            validateBody = { it.startsWith("[") },
        )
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

    private fun parseNumberValue(raw: Any?): Double? {
        val parsed = when (raw) {
            is Number -> raw.toDouble()
            is String -> raw.trim().toDoubleOrNull()
            else -> null
        }
        return if (parsed != null && parsed.isFinite()) parsed else null
    }

    private fun parseFetchValuesBody(body: String, feedIds: List<Int>): Map<Int, Double?>? {
        val trimmed = body.trim()
        if (trimmed.startsWith("[")) {
            val arr = JSONArray(trimmed)
            if (arr.length() == 0) return emptyMap()
            var allFalse = true
            val result = mutableMapOf<Int, Double?>()
            for (i in feedIds.indices) {
                if (i >= arr.length()) break
                val raw = arr.opt(i)
                if (raw != false) {
                    allFalse = false
                }
                result[feedIds[i]] = parseNumberValue(raw)
            }
            // Emoncms returns `[false, false, ...]` when Authorization header is ignored/unauthorized.
            if (allFalse && arr.length() >= feedIds.size) {
                return null
            }
            return result
        }
        if (trimmed.startsWith("{")) {
            val obj = JSONObject(trimmed)
            if (obj.has("success") && !obj.optBoolean("success", true)) {
                return null
            }
            val result = mutableMapOf<Int, Double?>()
            for (id in feedIds) {
                if (obj.has(id.toString())) {
                    result[id] = parseNumberValue(obj.opt(id.toString()))
                }
            }
            return result
        }
        return null
    }

    fun fetchLatestValues(baseUrl: String, apiKey: String, feedIds: List<Int>): Map<Int, Double?> {
        if (feedIds.isEmpty()) return emptyMap()
        val cleanBase = baseUrl.trimEnd('/')
        val idsParam = feedIds.joinToString(",")
        return try {
            val body = requestJsonWithAuthFallback(
                urlString = "$cleanBase/feed/fetch.json?ids=$idsParam",
                apiKey = apiKey,
                validateBody = { candidate ->
                    try {
                        parseFetchValuesBody(candidate, feedIds) != null
                    } catch (_: Exception) {
                        false
                    }
                },
            )
            parseFetchValuesBody(body, feedIds)
                ?: throw WidgetApiException("Sync error", "Unexpected response from feed/fetch.json")
        } catch (fetchErr: Exception) {
            // If feed/fetch.json failed due to endpoint/format incompatibility, fall back to feed/list.json.
            val shouldFallbackToList = fetchErr is JSONException ||
                (fetchErr is WidgetApiException &&
                    fetchErr.httpCode != HttpURLConnection.HTTP_UNAUTHORIZED &&
                    fetchErr.httpCode != HttpURLConnection.HTTP_FORBIDDEN &&
                    fetchErr.shortStatus != "HTTPS req." &&
                    fetchErr.shortStatus != "SSL error")
            if (!shouldFallbackToList) {
                throw fetchErr
            }
            val requested = feedIds.toSet()
            val allFeeds = fetchFeeds(cleanBase, apiKey)
            val mapped = mutableMapOf<Int, Double?>()
            for (feed in allFeeds) {
                if (feed.id in requested) {
                    mapped[feed.id] = feed.value
                }
            }
            mapped
        }
    }
}
