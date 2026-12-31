package org.emoncms.myapps

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import java.util.concurrent.Executors

/**
 * Compact resizable 2x1 Android home screen widget displaying a single live Emoncms feed value.
 */
class SingleFeedWidgetProvider : AppWidgetProvider() {
    companion object {
        private val executor = Executors.newSingleThreadExecutor()

        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, SingleFeedWidgetProvider::class.java)
            )
            if (ids.isEmpty()) return
            executor.execute {
                for (id in ids) {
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
            val config = EmoncmsWidgetStore.loadSingleConfig(context, appWidgetId) ?: return
            if (config.feedId <= 0) return

            val generation = EmoncmsWidgetStore.currentAccountGeneration(config.accountId)
            val creds = EmoncmsWidgetStore.resolveCredentials(context, config.accountId)
            if (creds == null) {
                EmoncmsWidgetStore.clearWidgetsForAccount(context, config.accountId)
                return
            }

            if (!EmoncmsWidgetStore.commitWidgetUpdateIfValid(
                    context,
                    config.accountId,
                    generation,
                ) {
                    updateWidgetViews(context, manager, appWidgetId, config, statusOverride = "Updating…")
                }
            ) {
                return
            }
            try {
                val (baseUrl, apiKey) = creds
                val values = EmoncmsWidgetApi.fetchLatestValues(baseUrl, apiKey, listOf(config.feedId))
                EmoncmsWidgetStore.commitWidgetUpdateIfValid(
                    context,
                    config.accountId,
                    generation,
                ) {
                    val updated = config.copy(
                        lastValue = values[config.feedId] ?: config.lastValue,
                        lastUpdatedMs = System.currentTimeMillis(),
                    )
                    EmoncmsWidgetStore.saveSingleConfig(context, updated)
                    updateWidgetViews(context, manager, appWidgetId, updated)
                }
            } catch (_: Exception) {
                EmoncmsWidgetStore.commitWidgetUpdateIfValid(
                    context,
                    config.accountId,
                    generation,
                ) {
                    updateWidgetViews(
                        context,
                        manager,
                        appWidgetId,
                        config,
                        statusOverride = "Offline • ${EmoncmsWidgetStore.formatUpdatedTime(config.lastUpdatedMs)}",
                    )
                }
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val pendingResult = goAsync()
        executor.execute {
            try {
                for (id in appWidgetIds) {
                    refreshSingleWidgetSync(context, appWidgetManager, id)
                }
            } finally {
                pendingResult.finish()
            }
        }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            EmoncmsWidgetStore.deleteSingleConfig(context, id)
        }
    }
}
