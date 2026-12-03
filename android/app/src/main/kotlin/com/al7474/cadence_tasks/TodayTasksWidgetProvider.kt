package com.al7474.cadence_tasks

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.content.res.Configuration
import android.net.Uri
import android.os.Bundle
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONException
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class TodayTasksWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val snapshot = readSnapshot(widgetData)
        val currentDate = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val snapshotIsCurrent = snapshot?.optString("date") == currentDate
        val tasks = if (snapshotIsCurrent) snapshot?.optJSONArray("tasks") else null
        val pendingCount = if (snapshotIsCurrent) {
            snapshot?.optInt("pendingCount", 0) ?: 0
        } else {
            0
        }

        for (widgetId in appWidgetIds) {
            val options = appWidgetManager.getAppWidgetOptions(widgetId)
            val portrait = context.resources.configuration.orientation ==
                Configuration.ORIENTATION_PORTRAIT
            val heightOption = if (portrait) {
                AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT
            } else {
                AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
            }
            val fallbackHeightOption = if (portrait) {
                AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
            } else {
                AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT
            }
            val widgetHeightDp = options.getInt(
                heightOption,
                options.getInt(fallbackHeightOption, DEFAULT_WIDGET_HEIGHT_DP),
            )
            val visibleTaskLimit = (
                (widgetHeightDp - FIXED_CONTENT_HEIGHT_DP) / TASK_ROW_HEIGHT_DP
            ).coerceIn(0, MAX_VISIBLE_TASKS)
            val visibleTaskCount = minOf(pendingCount, visibleTaskLimit)
            val views = RemoteViews(context.packageName, R.layout.today_tasks_widget)
            applyManualTheme(
                context,
                views,
                widgetData.getString(THEME_MODE_KEY, SYSTEM_THEME_MODE),
            )
            val launchIntent = HomeWidgetLaunchIntent.getActivity(
                context,
                MainActivity::class.java,
                Uri.parse("cadence-tasks://today"),
            )
            views.setOnClickPendingIntent(R.id.today_tasks_widget_root, launchIntent)
            views.setTextViewText(
                R.id.today_tasks_widget_date,
                if (snapshotIsCurrent) {
                    snapshot?.optString("dateLabel").orEmpty()
                } else {
                    SimpleDateFormat("EEE, MMM d", Locale.getDefault()).format(Date())
                },
            )
            views.setTextViewText(
                R.id.today_tasks_widget_count,
                if (snapshotIsCurrent && pendingCount > 0) {
                    context.resources.getQuantityString(
                        R.plurals.today_widget_pending_count,
                        pendingCount,
                        pendingCount,
                    )
                } else {
                    ""
                },
            )

            val taskRowIds = intArrayOf(
                R.id.today_tasks_widget_row_1,
                R.id.today_tasks_widget_row_2,
                R.id.today_tasks_widget_row_3,
                R.id.today_tasks_widget_row_4,
                R.id.today_tasks_widget_row_5,
                R.id.today_tasks_widget_row_6,
            )
            val taskTitleIds = intArrayOf(
                R.id.today_tasks_widget_task_1,
                R.id.today_tasks_widget_task_2,
                R.id.today_tasks_widget_task_3,
                R.id.today_tasks_widget_task_4,
                R.id.today_tasks_widget_task_5,
                R.id.today_tasks_widget_task_6,
            )
            val completeButtonIds = intArrayOf(
                R.id.today_tasks_widget_complete_1,
                R.id.today_tasks_widget_complete_2,
                R.id.today_tasks_widget_complete_3,
                R.id.today_tasks_widget_complete_4,
                R.id.today_tasks_widget_complete_5,
                R.id.today_tasks_widget_complete_6,
            )
            for (index in taskRowIds.indices) {
                val task = if (index < visibleTaskCount) {
                    tasks?.optJSONObject(index)
                } else {
                    null
                }
                val rowId = taskRowIds[index]
                val titleId = taskTitleIds[index]
                val completeButtonId = completeButtonIds[index]
                if (task == null) {
                    views.setViewVisibility(rowId, android.view.View.GONE)
                } else {
                    val timeLabel = task.optString("timeLabel", "Any time")
                    val title = task.optString("title", "")
                    views.setTextViewText(titleId, "$timeLabel  $title")
                    views.setViewVisibility(rowId, android.view.View.VISIBLE)
                    val itemId = task.optString("id")
                    if (itemId.isNotBlank()) {
                        val completeUri = Uri.Builder()
                            .scheme("cadence-tasks")
                            .authority("complete")
                            .appendQueryParameter("itemId", itemId)
                            .build()
                        views.setOnClickPendingIntent(
                            completeButtonId,
                            HomeWidgetBackgroundIntent.getBroadcast(context, completeUri),
                        )
                    } else {
                        views.setViewVisibility(completeButtonId, android.view.View.GONE)
                    }
                }
            }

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

            val hasTasks = snapshotIsCurrent && visibleTaskCount > 0
            views.setViewVisibility(
                R.id.today_tasks_widget_empty,
                if (hasTasks) android.view.View.GONE else android.view.View.VISIBLE,
            )
            views.setTextViewText(
                R.id.today_tasks_widget_empty,
                if (!snapshotIsCurrent) {
                    context.getString(R.string.today_widget_open_to_refresh)
                } else if (pendingCount > 0 && visibleTaskCount == 0) {
                    context.getString(R.string.today_widget_resize_to_see_tasks)
                } else {
                    context.getString(R.string.today_widget_empty)
                },
            )

            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        onUpdate(
            context,
            appWidgetManager,
            intArrayOf(appWidgetId),
            HomeWidgetPlugin.getData(context),
        )
    }

    private fun readSnapshot(widgetData: SharedPreferences): JSONObject? {
        val rawSnapshot = widgetData.getString(SNAPSHOT_KEY, null) ?: return null
        return try {
            JSONObject(rawSnapshot)
        } catch (_: JSONException) {
            null
        }
    }

    private fun applyManualTheme(
        context: Context,
        views: RemoteViews,
        themeMode: String?,
    ) {
        val isDark = when (themeMode) {
            "dark" -> true
            "light" -> false
            else -> return
        }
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
        val taskTitleIds = intArrayOf(
            R.id.today_tasks_widget_task_1,
            R.id.today_tasks_widget_task_2,
            R.id.today_tasks_widget_task_3,
            R.id.today_tasks_widget_task_4,
            R.id.today_tasks_widget_task_5,
            R.id.today_tasks_widget_task_6,
        )
        val completeButtonIds = intArrayOf(
            R.id.today_tasks_widget_complete_1,
            R.id.today_tasks_widget_complete_2,
            R.id.today_tasks_widget_complete_3,
            R.id.today_tasks_widget_complete_4,
            R.id.today_tasks_widget_complete_5,
            R.id.today_tasks_widget_complete_6,
        )
        for (viewId in taskTitleIds) {
            views.setTextColor(viewId, ContextCompat.getColor(context, primaryText))
        }
        for (viewId in completeButtonIds) {
            views.setTextColor(viewId, ContextCompat.getColor(context, accent))
        }
    }

    private companion object {
        const val SNAPSHOT_KEY = "today_tasks_snapshot"
        const val THEME_MODE_KEY = "today_tasks_theme_mode"
        const val SYSTEM_THEME_MODE = "system"
        const val DEFAULT_WIDGET_HEIGHT_DP = 240
        const val FIXED_CONTENT_HEIGHT_DP = 138
        const val TASK_ROW_HEIGHT_DP = 26
        const val MAX_VISIBLE_TASKS = 6
    }
}
