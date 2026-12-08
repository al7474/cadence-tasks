package com.al7474.cadence_tasks

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import es.antonborri.home_widget.HomeWidgetBackgroundReceiver
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

class TodayTasksWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val data = readTodayWidgetData(widgetData)
        val hasTasks = data.isCurrent && data.tasks.isNotEmpty()

        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.today_tasks_widget)
            applyManualTheme(
                context,
                views,
                widgetData.getString(TODAY_WIDGET_THEME_MODE_KEY, TODAY_WIDGET_SYSTEM_THEME_MODE),
            )
            val launchIntent = HomeWidgetLaunchIntent.getActivity(
                context,
                MainActivity::class.java,
                Uri.parse("cadence-tasks://today"),
            )
            views.setOnClickPendingIntent(R.id.today_tasks_widget_root, launchIntent)
            views.setTextViewText(
                R.id.today_tasks_widget_date,
                data.dateLabel,
            )
            views.setTextViewText(
                R.id.today_tasks_widget_count,
                if (data.isCurrent && data.pendingCount > 0) {
                    context.resources.getQuantityString(
                        R.plurals.today_widget_pending_count,
                        data.pendingCount,
                        data.pendingCount,
                    )
                } else {
                    ""
                },
            )
            views.setRemoteAdapter(
                R.id.today_tasks_widget_list,
                Intent(context, TodayTasksWidgetService::class.java)
                    .setData(Uri.parse("cadence-tasks://widget/$widgetId")),
            )
            views.setPendingIntentTemplate(
                R.id.today_tasks_widget_list,
                completeActionTemplate(context),
            )

            val quickAddUri = Uri.parse(
                "cadence-tasks://quick-add?request=${System.currentTimeMillis()}",
            )
            views.setOnClickPendingIntent(
                R.id.today_tasks_widget_add_task,
                HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    quickAddUri,
                ),
            )

            views.setViewVisibility(
                R.id.today_tasks_widget_list,
                if (hasTasks) android.view.View.VISIBLE else android.view.View.GONE,
            )
            views.setViewVisibility(
                R.id.today_tasks_widget_empty,
                if (hasTasks) android.view.View.GONE else android.view.View.VISIBLE,
            )
            views.setTextViewText(
                R.id.today_tasks_widget_empty,
                if (!data.isCurrent) {
                    context.getString(R.string.today_widget_open_to_refresh)
                } else {
                    context.getString(R.string.today_widget_empty)
                },
            )

            appWidgetManager.updateAppWidget(widgetId, views)
        }
        appWidgetManager.notifyAppWidgetViewDataChanged(
            appWidgetIds,
            R.id.today_tasks_widget_list,
        )
    }

    private fun completeActionTemplate(context: Context): PendingIntent {
        // Mirrors the background action home_widget uses for its completion broadcasts, but as a
        // mutable template so each list row can supply its own task id through fill-in data.
        val intent = Intent(context, HomeWidgetBackgroundReceiver::class.java)
            .setAction(HOME_WIDGET_BACKGROUND_ACTION)
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 31) {
            flags = flags or PendingIntent.FLAG_MUTABLE
        }
        return PendingIntent.getBroadcast(context, 0, intent, flags)
    }

    private fun applyManualTheme(
        context: Context,
        views: RemoteViews,
        themeMode: String?,
    ) {
        val isDark = manualDarkTheme(themeMode) ?: return
        val primaryText = if (isDark) {
            R.color.today_widget_dark_primary_text
        } else {
            R.color.today_widget_light_primary_text
        }
        val secondaryText = if (isDark) {
            R.color.today_widget_dark_secondary_text
        } else {
            R.color.today_widget_light_secondary_text
        }
        val accent = if (isDark) {
            R.color.today_widget_dark_accent
        } else {
            R.color.today_widget_light_accent
        }
        val buttonText = if (isDark) {
            R.color.today_widget_dark_on_accent
        } else {
            R.color.today_widget_light_on_accent
        }

        views.setInt(
            R.id.today_tasks_widget_root,
            "setBackgroundResource",
            if (isDark) {
                R.drawable.today_tasks_widget_background_dark
            } else {
                R.drawable.today_tasks_widget_background_light
            },
        )
        views.setInt(
            R.id.today_tasks_widget_add_task,
            "setBackgroundResource",
            if (isDark) {
                R.drawable.today_widget_add_button_dark
            } else {
                R.drawable.today_widget_add_button_light
            },
        )
        views.setTextColor(
            R.id.today_tasks_widget_heading,
            ContextCompat.getColor(context, primaryText),
        )
        views.setTextColor(
            R.id.today_tasks_widget_date,
            ContextCompat.getColor(context, secondaryText),
        )
        views.setTextColor(
            R.id.today_tasks_widget_count,
            ContextCompat.getColor(context, accent),
        )
        views.setTextColor(
            R.id.today_tasks_widget_empty,
            ContextCompat.getColor(context, secondaryText),
        )
        views.setTextColor(
            R.id.today_tasks_widget_add_task,
            ContextCompat.getColor(context, buttonText),
        )
    }

    private companion object {
        const val HOME_WIDGET_BACKGROUND_ACTION = "es.antonborri.home_widget.action.BACKGROUND"
    }
}
