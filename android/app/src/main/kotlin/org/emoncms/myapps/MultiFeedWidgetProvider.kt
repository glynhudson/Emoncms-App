package org.emoncms.myapps

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import java.util.concurrent.Executors

/**
 * Resizable 4x2 Android home screen summary widget displaying 1 to 6 live Emoncms feeds.
 */
class MultiFeedWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_REFRESH = "org.emoncms.myapps.MULTI_WIDGET_REFRESH"
        const val MAX_FEEDS = 6
        private val executor = Executors.newSingleThreadExecutor()

        private val rowIds = intArrayOf(
            R.id.row_feed_0,
            R.id.row_feed_1,
            R.id.row_feed_2,
            R.id.row_feed_3,
            R.id.row_feed_4,
            R.id.row_feed_5,
        )
        private val nameIds = intArrayOf(
            R.id.tv_name_0,
            R.id.tv_name_1,
            R.id.tv_name_2,
            R.id.tv_name_3,
            R.id.tv_name_4,
            R.id.tv_name_5,
        )
        private val valueIds = intArrayOf(
            R.id.tv_value_0,
            R.id.tv_value_1,
            R.id.tv_value_2,
            R.id.tv_value_3,
            R.id.tv_value_4,
            R.id.tv_value_5,
        )

        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, MultiFeedWidgetProvider::class.java)
            )
            if (ids.isEmpty()) return
            executor.execute {
                for (id in ids) {
                    refreshMultiWidgetSync(context, manager, id)
                }
            }
        }

        fun updateWidgetViews(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
            config: MultiFeedWidgetConfig,
            statusOverride: String? = null,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_multi_feed)
            views.setTextViewText(R.id.tv_widget_title, config.title.ifBlank { config.accountName })
            views.setTextViewText(
                R.id.tv_widget_updated,
                statusOverride ?: EmoncmsWidgetStore.formatUpdatedTime(config.lastUpdatedMs),
            )

            for (i in 0 until MAX_FEEDS) {
                if (i < config.feeds.size) {
                    val feed = config.feeds[i]
                    views.setViewVisibility(rowIds[i], View.VISIBLE)
                    views.setTextViewText(nameIds[i], feed.name)
                    views.setTextViewText(
                        valueIds[i],
                        EmoncmsWidgetStore.formatValue(feed.value, feed.unit),
                    )
                } else {
                    views.setViewVisibility(rowIds[i], View.GONE)
                }
            }

            // Tap card body -> launch Emoncms app
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                appWidgetId + 20000,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_multi_root, openPending)

            // Tap refresh icon -> instant live refresh
            val refreshIntent = Intent(context, MultiFeedWidgetProvider::class.java).apply {
                action = ACTION_REFRESH
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
            }
            val refreshPending = PendingIntent.getBroadcast(
                context,
                appWidgetId + 30000,
                refreshIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.btn_refresh, refreshPending)

            manager.updateAppWidget(appWidgetId, views)
        }

        fun refreshMultiWidgetSync(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val config = EmoncmsWidgetStore.loadMultiConfig(context, appWidgetId) ?: return
            if (config.feeds.isEmpty()) return

            updateWidgetViews(context, manager, appWidgetId, config, statusOverride = "Updating…")
            try {
                val (baseUrl, apiKey) = EmoncmsWidgetStore.resolveCredentials(
                    context,
                    config.accountId,
                    config.baseUrl,
                    config.apiKey,
                )
                if (baseUrl.isBlank() || apiKey.isBlank()) {
                    updateWidgetViews(context, manager, appWidgetId, config, statusOverride = "Check account")
                    return
                }
                val feedIds = config.feeds.map { it.id }
                val values = EmoncmsWidgetApi.fetchLatestValues(baseUrl, apiKey, feedIds)
                val updatedFeeds = config.feeds.map { f ->
                    f.copy(value = values[f.id] ?: f.value)
                }
                val updated = config.copy(
                    baseUrl = baseUrl,
                    apiKey = apiKey,
                    feeds = updatedFeeds,
                    lastUpdatedMs = System.currentTimeMillis(),
                )
                EmoncmsWidgetStore.saveMultiConfig(context, updated)
                updateWidgetViews(context, manager, appWidgetId, updated)
            } catch (_: Exception) {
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

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val pendingResult = goAsync()
        executor.execute {
            try {
                for (id in appWidgetIds) {
                    refreshMultiWidgetSync(context, appWidgetManager, id)
                }
            } finally {
                pendingResult.finish()
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            val appWidgetId = intent.getIntExtra(
                AppWidgetManager.EXTRA_APPWIDGET_ID,
                AppWidgetManager.INVALID_APPWIDGET_ID,
            )
            val manager = AppWidgetManager.getInstance(context)
            val pendingResult = goAsync()
            executor.execute {
                try {
                    if (appWidgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
                        refreshMultiWidgetSync(context, manager, appWidgetId)
                    } else {
                        val ids = manager.getAppWidgetIds(
                            ComponentName(context, MultiFeedWidgetProvider::class.java)
                        )
                        for (id in ids) {
                            refreshMultiWidgetSync(context, manager, id)
                        }
                    }
                } finally {
                    pendingResult.finish()
                }
            }
        }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            EmoncmsWidgetStore.deleteMultiConfig(context, id)
        }
    }
}
