package org.emoncms.myapps

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Non-exported BroadcastReceiver handling manual tap-to-refresh PendingIntents
 * from Emoncms home screen widgets, preventing third-party apps from flooding
 * widget refresh broadcasts.
 */
class WidgetRefreshReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_REFRESH_SINGLE = "org.emoncms.myapps.INTERNAL_SINGLE_WIDGET_REFRESH"
        const val ACTION_REFRESH_MULTI = "org.emoncms.myapps.INTERNAL_MULTI_WIDGET_REFRESH"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val appWidgetId = intent.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        )
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) return

        val action = intent.action ?: return
        if (action != ACTION_REFRESH_SINGLE && action != ACTION_REFRESH_MULTI) return

        val manager = AppWidgetManager.getInstance(context)
        val pendingResult = goAsync()
        EmoncmsWidgetStore.refreshExecutor.execute {
            try {
                when (action) {
                    ACTION_REFRESH_SINGLE -> SingleFeedWidgetProvider.refreshSingleWidgetSync(
                        context,
                        manager,
                        appWidgetId,
                    )
                    ACTION_REFRESH_MULTI -> MultiFeedWidgetProvider.refreshMultiWidgetSync(
                        context,
                        manager,
                        appWidgetId,
                    )
                }
            } finally {
                pendingResult.finish()
            }
        }
    }
}
