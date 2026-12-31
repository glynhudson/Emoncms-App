package org.emoncms.myapps

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.view.View
import android.widget.RemoteViews

/**
 * Resizable 4x2 Android home screen summary widget displaying 1 to 6 live Emoncms feeds.
 */
class MultiFeedWidgetProvider : AppWidgetProvider() {
    companion object {
        const val MAX_FEEDS = 6
        private const val TAG = "EmoncmsMultiWidget"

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

        fun refreshAll(context: Context, excludeAccountId: String? = null) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, MultiFeedWidgetProvider::class.java)
            )
            if (ids.isEmpty()) return
            for (id in ids) {
                EmoncmsWidgetStore.refreshExecutor.execute {
                    if (excludeAccountId != null) {
                        val existing = EmoncmsWidgetStore.loadMultiConfig(context, id)
                        if (existing != null && existing.accountId == excludeAccountId) {
                            return@execute
                        }
                    }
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

            // Tap refresh icon -> instant live refresh via non-exported receiver
            val refreshIntent = Intent(context, WidgetRefreshReceiver::class.java).apply {
                action = WidgetRefreshReceiver.ACTION_REFRESH_MULTI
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
            synchronized(EmoncmsWidgetStore.widgetLock(appWidgetId)) {
                val config = EmoncmsWidgetStore.loadMultiConfig(context, appWidgetId) ?: return@synchronized
                if (config.feeds.isEmpty()) return@synchronized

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
                    val feedIds = config.feeds.map { it.id }
                    val values = EmoncmsWidgetApi.fetchLatestValues(baseUrl, apiKey, feedIds)
                    EmoncmsWidgetStore.commitWidgetUpdateIfValid(
                        context,
                        config.accountId,
                        generation,
                    ) {
                        val latest = EmoncmsWidgetStore.loadMultiConfig(context, appWidgetId) ?: config
                        val updatedFeeds = latest.feeds.map { f ->
                            f.copy(value = values[f.id] ?: f.value)
                        }
                        val updated = latest.copy(
                            feeds = updatedFeeds,
                            lastUpdatedMs = System.currentTimeMillis(),
                        )
                        EmoncmsWidgetStore.saveMultiConfig(context, updated)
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
                        val latest = EmoncmsWidgetStore.loadMultiConfig(context, appWidgetId) ?: config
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
                { refreshMultiWidgetSync(context, appWidgetManager, id) }
            },
        )
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val config = EmoncmsWidgetStore.loadMultiConfig(context, appWidgetId) ?: return
        updateWidgetViews(context, appWidgetManager, appWidgetId, config)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            EmoncmsWidgetStore.deleteMultiConfig(context, id)
        }
    }
}
