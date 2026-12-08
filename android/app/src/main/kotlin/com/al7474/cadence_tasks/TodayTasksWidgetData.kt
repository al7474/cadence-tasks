package com.al7474.cadence_tasks

import android.content.SharedPreferences
import org.json.JSONException
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

internal const val TODAY_WIDGET_SNAPSHOT_KEY = "today_tasks_snapshot"
internal const val TODAY_WIDGET_THEME_MODE_KEY = "today_tasks_theme_mode"
internal const val TODAY_WIDGET_SYSTEM_THEME_MODE = "system"

internal data class TodayWidgetTask(
    val id: String,
    val timeLabel: String,
    val title: String,
)

internal class TodayWidgetData(
    val isCurrent: Boolean,
    val dateLabel: String,
    val pendingCount: Int,
    val tasks: List<TodayWidgetTask>,
)

internal fun readTodayWidgetData(widgetData: SharedPreferences): TodayWidgetData {
    val now = Date()
    val snapshot = widgetData.getString(TODAY_WIDGET_SNAPSHOT_KEY, null)?.let {
        try {
            JSONObject(it)
        } catch (_: JSONException) {
            null
        }
    }
    val currentDate = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now)
    if (snapshot == null || snapshot.optString("date") != currentDate) {
        return TodayWidgetData(
            isCurrent = false,
            dateLabel = SimpleDateFormat("EEE, MMM d", Locale.getDefault()).format(now),
            pendingCount = 0,
            tasks = emptyList(),
        )
    }

    val taskArray = snapshot.optJSONArray("tasks")
    val tasks = buildList {
        for (index in 0 until (taskArray?.length() ?: 0)) {
            val task = taskArray?.optJSONObject(index) ?: continue
            add(
                TodayWidgetTask(
                    id = task.optString("id"),
                    timeLabel = task.optString("timeLabel", "Any time"),
                    title = task.optString("title", ""),
                ),
            )
        }
    }
    return TodayWidgetData(
        isCurrent = true,
        dateLabel = snapshot.optString("dateLabel"),
        pendingCount = snapshot.optInt("pendingCount", 0),
        tasks = tasks,
    )
}

// Returns null when the widget should follow the system appearance.
internal fun manualDarkTheme(themeMode: String?): Boolean? = when (themeMode) {
    "dark" -> true
    "light" -> false
    else -> null
}
