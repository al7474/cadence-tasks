package com.al7474.cadence_tasks

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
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
            val views = RemoteViews(context.packageName, R.layout.today_tasks_widget)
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

            val taskViewIds = intArrayOf(
                R.id.today_tasks_widget_task_1,
                R.id.today_tasks_widget_task_2,
                R.id.today_tasks_widget_task_3,
                R.id.today_tasks_widget_task_4,
            )
            for (index in taskViewIds.indices) {
                val task = tasks?.optJSONObject(index)
                val viewId = taskViewIds[index]
                if (task == null) {
                    views.setViewVisibility(viewId, android.view.View.GONE)
                } else {
                    val timeLabel = task.optString("timeLabel", "Any time")
                    val title = task.optString("title", "")
                    views.setTextViewText(viewId, "$timeLabel  $title")
                    views.setViewVisibility(viewId, android.view.View.VISIBLE)
                }
            }

            val hasTasks = snapshotIsCurrent && pendingCount > 0
            views.setViewVisibility(
                R.id.today_tasks_widget_empty,
                if (hasTasks) android.view.View.GONE else android.view.View.VISIBLE,
            )
            views.setTextViewText(
                R.id.today_tasks_widget_empty,
                if (!snapshotIsCurrent) {
                    context.getString(R.string.today_widget_open_to_refresh)
                } else {
                    context.getString(R.string.today_widget_empty)
                },
            )

            val remainingCount = if (snapshotIsCurrent) {
                snapshot?.optInt("remainingCount", 0) ?: 0
            } else {
                0
            }
            views.setViewVisibility(
                R.id.today_tasks_widget_more,
                if (remainingCount > 0) android.view.View.VISIBLE else android.view.View.GONE,
            )
            if (remainingCount > 0) {
                views.setTextViewText(
                    R.id.today_tasks_widget_more,
                    context.resources.getQuantityString(
                        R.plurals.today_widget_more_count,
                        remainingCount,
                        remainingCount,
                    ),
                )
            }

            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun readSnapshot(widgetData: SharedPreferences): JSONObject? {
        val rawSnapshot = widgetData.getString(SNAPSHOT_KEY, null) ?: return null
        return try {
            JSONObject(rawSnapshot)
        } catch (_: JSONException) {
            null
        }
    }

    private companion object {
        const val SNAPSHOT_KEY = "today_tasks_snapshot"
    }
}
