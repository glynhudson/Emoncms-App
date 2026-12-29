package org.emoncms.myapps

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val MIGRATION_CHANNEL = "org.emoncms.myapps/legacy_migration"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MIGRATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readLegacyAccounts" -> result.success(readLegacyAccounts())
                    "refreshWidgets" -> {
                        SingleFeedWidgetProvider.refreshAll(applicationContext)
                        MultiFeedWidgetProvider.refreshAll(applicationContext)
                        result.success(true)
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
}
