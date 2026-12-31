package org.emoncms.myapps

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.widget.RemoteViews

/**
 * Compact resizable 2x1 Android home screen widget displaying a single live Emoncms feed value.
 */
class SingleFeedWidgetProvider : AppWidgetProvider() {
    companion object {
        private const val TAG = "EmoncmsSingleWidget"

        fun refreshAll(context: Context, excludeAccountId: String? = null) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, SingleFeedWidgetProvider::class.java)
            )
            if (ids.isEmpty()) return
            for (id in ids) {
                EmoncmsWidgetStore.refreshExecutor.execute {
                    if (excludeAccountId != null) {
                        val existing = EmoncmsWidgetStore.loadSingleConfig(context, id)
                        if (existing != null && existing.accountId == excludeAccountId) {
                            return@execute
                        }
                    }
                    refreshSingleWidgetSync(context, manager, id)
                }
            }
        }

        fun updateWidgetViews(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
            config: SingleFeedWidgetConfig,
            statusOverride: String? = null,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_single_feed)
            views.setTextViewText(R.id.tv_feed_label, config.label.ifBlank { config.feedName })
            views.setTextViewText(
                R.id.tv_feed_value,
                EmoncmsWidgetStore.formatValue(config.lastValue, config.feedUnit),
            )
            val subtitle = statusOverride
                ?: "${EmoncmsWidgetStore.formatUpdatedTime(config.lastUpdatedMs)} • ${config.accountName}"
            views.setTextViewText(R.id.tv_feed_updated, subtitle)

            // Tap card body -> launch Emoncms app
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                appWidgetId,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_single_root, openPending)

            // Tap refresh icon -> instant live refresh via non-exported receiver
            val refreshIntent = Intent(context, WidgetRefreshReceiver::class.java).apply {
                action = WidgetRefreshReceiver.ACTION_REFRESH_SINGLE
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
            }
            val refreshPending = PendingIntent.getBroadcast(
                context,
                appWidgetId + 10000,
                refreshIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.btn_refresh, refreshPending)

            manager.updateAppWidget(appWidgetId, views)
        }

        fun refreshSingleWidgetSync(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            synchronized(EmoncmsWidgetStore.widgetLock(appWidgetId)) {
                val config = EmoncmsWidgetStore.loadSingleConfig(context, appWidgetId) ?: return@synchronized
                if (config.feedId <= 0) return@synchronized

                val generation = EmoncmsWidgetStore.currentAccountGeneration(config.accountId)
                val creds = EmoncmsWidgetStore.resolveCredentials(context, config.accountId)
                if (creds == null) {
                    EmoncmsWidgetStore.clearWidgetsForAccount(context, config.accountId)
                    return@synchronized
                }

                if (!EmoncmsWidgetStore.commitWidgetUpdateIfValid(
                        context,
                        config.accountId,
                        generation,
                    ) {
                        updateWidgetViews(context, manager, appWidgetId, config, statusOverride = "Updating…")
                    }
                ) {
                    return@synchronized
                }
                try {
                    val (baseUrl, apiKey) = creds
                    val values = EmoncmsWidgetApi.fetchLatestValues(baseUrl, apiKey, listOf(config.feedId))
                    EmoncmsWidgetStore.commitWidgetUpdateIfValid(
                        context,
                        config.accountId,
                        generation,
                    ) {
                        val latest = EmoncmsWidgetStore.loadSingleConfig(context, appWidgetId) ?: config
                        val updated = latest.copy(
                            lastValue = values[latest.feedId] ?: latest.lastValue,
                            lastUpdatedMs = System.currentTimeMillis(),
                        )
                        EmoncmsWidgetStore.saveSingleConfig(context, updated)
                        updateWidgetViews(context, manager, appWidgetId, updated)
                    }
                } catch (e: Exception) {
                    val errorLabel = EmoncmsWidgetApi.classifyError(e)
                    Log.w(TAG, "Widget $appWidgetId refresh failed: $errorLabel (${e.javaClass.simpleName})")
                    EmoncmsWidgetStore.commitWidgetUpdateIfValid(
                        context,
                        config.accountId,
                        generation,
                    ) {
                        val latest = EmoncmsWidgetStore.loadSingleConfig(context, appWidgetId) ?: config
                        // If a concurrent refresh (e.g., in-app sync) already succeeded, do not overwrite it with an error.
                        if (latest.lastUpdatedMs > config.lastUpdatedMs) {
                            updateWidgetViews(context, manager, appWidgetId, latest)
                        } else {
                            updateWidgetViews(
                                context,
                                manager,
                                appWidgetId,
                                latest,
                                statusOverride = "$errorLabel • ${EmoncmsWidgetStore.formatUpdatedTime(latest.lastUpdatedMs)}",
                            )
                        }
                    }
                }
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        if (appWidgetIds.isEmpty()) return
        val pendingResult = goAsync()
        EmoncmsWidgetStore.runWithPendingResult(
            pendingResult,
            appWidgetIds.map { id ->
                { refreshSingleWidgetSync(context, appWidgetManager, id) }
            },
        )
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val config = EmoncmsWidgetStore.loadSingleConfig(context, appWidgetId) ?: return
        updateWidgetViews(context, appWidgetManager, appWidgetId, config)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            EmoncmsWidgetStore.deleteSingleConfig(context, id)
        }
    }
}
