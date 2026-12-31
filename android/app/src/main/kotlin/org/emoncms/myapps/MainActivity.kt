package org.emoncms.myapps

import android.content.Context
import android.os.Build
import android.webkit.CookieManager
import android.webkit.WebStorage
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val MIGRATION_CHANNEL = "org.emoncms.myapps/legacy_migration"
        private const val SECURE_STORAGE_CHANNEL = "org.emoncms.myapps/secure_storage"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MIGRATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readLegacyAccounts" -> result.success(readLegacyAccounts())
                    "clearLegacyAccounts" -> {
                        clearLegacyAccounts()
                        result.success(true)
                    }
                    "refreshWidgets" -> {
                        SingleFeedWidgetProvider.refreshAll(applicationContext)
                        MultiFeedWidgetProvider.refreshAll(applicationContext)
                        result.success(true)
                    }
                    "rebindWidgets" -> {
                        EmoncmsWidgetStore.refreshExecutor.execute {
                            EmoncmsWidgetStore.rebindAllWidgets(applicationContext)
                        }
                        result.success(true)
                    }
                    "syncWidgetsWithFeeds" -> {
                        val accountId = call.argument<String>("accountId")?.trim().orEmpty()
                        val rawValues = call.argument<Map<*, *>>("values")
                        val parsedValues = mutableMapOf<Int, Double>()
                        if (rawValues != null) {
                            for ((k, v) in rawValues) {
                                val feedId = k?.toString()?.toIntOrNull() ?: continue
                                val numeric = when (v) {
                                    is Number -> v.toDouble()
                                    is String -> v.toDoubleOrNull()
                                    else -> null
                                }
                                if (numeric != null && numeric.isFinite()) {
                                    parsedValues[feedId] = numeric
                                }
                            }
                        }
                        if (accountId.isNotEmpty() && parsedValues.isNotEmpty()) {
                            EmoncmsWidgetStore.refreshExecutor.execute {
                                EmoncmsWidgetStore.applyLiveValuesForAccount(
                                    applicationContext,
                                    accountId,
                                    parsedValues,
                                )
                            }
                            SingleFeedWidgetProvider.refreshAll(
                                applicationContext,
                                excludeAccountId = accountId,
                            )
                            MultiFeedWidgetProvider.refreshAll(
                                applicationContext,
                                excludeAccountId = accountId,
                            )
                        } else {
                            SingleFeedWidgetProvider.refreshAll(applicationContext)
                            MultiFeedWidgetProvider.refreshAll(applicationContext)
                        }
                        result.success(true)
                    }
                    "clearWidgetsForAccount" -> {
                        val accountId = call.argument<String>("accountId")?.trim().orEmpty()
                        if (accountId.isNotEmpty()) {
                            EmoncmsWidgetStore.clearWidgetsForAccount(applicationContext, accountId)
                        }
                        result.success(true)
                    }
                    "scrubLegacyWidgetCredentials" -> {
                        result.success(
                            EmoncmsWidgetStore.scrubLegacyWidgetCredentials(applicationContext)
                        )
                    }
                    "clearWebViewData" -> {
                        clearWebViewData()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_STORAGE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readAllCredentials" -> {
                        when (val res = EmoncmsSecureStore.readAllCredentialsResult(applicationContext)) {
                            is EmoncmsSecureStore.ReadResult.Success -> result.success(res.credentials)
                            is EmoncmsSecureStore.ReadResult.Failure -> result.error(
                                "KEYSTORE_READ_ERROR",
                                res.reason,
                                null,
                            )
                        }
                    }
                    "writeAllCredentials" -> {
                        val raw = call.argument<Map<String, Any?>>("credentials")
                        if (raw == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val parsed = mutableMapOf<String, Map<String, String>>()
                        for ((accountId, value) in raw) {
                            val entryMap = value as? Map<*, *> ?: continue
                            val cleanEntry = mutableMapOf<String, String>()
                            val apiKey = entryMap["apiKey"]?.toString()?.trim().orEmpty()
                            val writeKey = entryMap["writeApiKey"]?.toString()?.trim().orEmpty()
                            if (apiKey.isNotEmpty()) cleanEntry["apiKey"] = apiKey
                            if (writeKey.isNotEmpty()) cleanEntry["writeApiKey"] = writeKey
                            if (cleanEntry.isNotEmpty()) {
                                parsed[accountId] = cleanEntry
                            }
                        }
                        result.success(
                            EmoncmsSecureStore.writeAllCredentials(applicationContext, parsed)
                        )
                    }
                    "deleteAccountCredentials" -> {
                        val accountId = call.argument<String>("accountId")?.trim().orEmpty()
                        val deleted = if (accountId.isNotEmpty()) {
                            EmoncmsSecureStore.deleteAccountCredentials(applicationContext, accountId)
                        } else {
                            true
                        }
                        result.success(deleted)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Reads saved accounts from the legacy Java Emoncms Android app (2.x) SharedPreferences
     * so users updating via Google Play keep their configured servers and API keys.
     */
    private fun readLegacyAccounts(): List<Map<String, Any>> {
        val defaultPrefs = getSharedPreferences("${packageName}_preferences", Context.MODE_PRIVATE)
        val rawIds = defaultPrefs.getString("accounts", "") ?: ""
        if (rawIds.isBlank()) {
            return emptyList()
        }
        val currentId = defaultPrefs.getString("app_current_account", "") ?: ""
        val migrated = mutableListOf<Map<String, Any>>()

        for (id in rawIds.split(",")) {
            val trimmedId = id.trim()
            if (trimmedId.isEmpty()) continue

            val accountPrefs = getSharedPreferences("emoncms_account_$trimmedId", Context.MODE_PRIVATE)
            val name = accountPrefs.getString("emoncms_name", "Emoncms") ?: "Emoncms"
            val url = accountPrefs.getString("emoncms_url", "") ?: ""
            val apiKey = accountPrefs.getString("emoncms_apikey", "") ?: ""
            val useSsl = accountPrefs.getBoolean("emoncms_usessl", true)

            if (url.isNotBlank() || apiKey.isNotBlank()) {
                migrated.add(
                    mapOf(
                        "id" to trimmedId,
                        "name" to name,
                        "url" to url.ifBlank { "emoncms.org" },
                        "apiKey" to apiKey,
                        "useSsl" to useSsl,
                        "isCurrent" to (trimmedId == currentId),
                    )
                )
            }
        }
        return migrated
    }

    /**
     * Removes plaintext legacy 2.x credential SharedPreferences after successful migration.
     */
    private fun clearLegacyAccounts() {
        val defaultPrefs = getSharedPreferences("${packageName}_preferences", Context.MODE_PRIVATE)
        val rawIds = defaultPrefs.getString("accounts", "") ?: ""
        for (id in rawIds.split(",")) {
            val trimmedId = id.trim()
            if (trimmedId.isEmpty()) continue
            val prefName = "emoncms_account_$trimmedId"
            getSharedPreferences(prefName, Context.MODE_PRIVATE).edit().clear().apply()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                deleteSharedPreferences(prefName)
            }
        }
        defaultPrefs.edit()
            .remove("accounts")
            .remove("app_current_account")
            .apply()
    }

    private fun clearWebViewData() {
        runOnUiThread {
            try {
                CookieManager.getInstance().removeAllCookies(null)
                CookieManager.getInstance().flush()
                WebStorage.getInstance().deleteAllData()
            } catch (_: Exception) {
                // Best-effort cleanup when WebView is unavailable.
            }
        }
    }
}
