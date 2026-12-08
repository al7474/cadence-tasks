package com.al7474.cadence_tasks

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import androidx.core.content.ContextCompat
import es.antonborri.home_widget.HomeWidgetPlugin

class TodayTasksWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsService.RemoteViewsFactory {
        return TodayTasksRemoteViewsFactory(applicationContext)
    }
}

private class TodayTasksRemoteViewsFactory(
    private val context: Context,
) : RemoteViewsService.RemoteViewsFactory {
    private var tasks: List<TodayWidgetTask> = emptyList()
    private var isDark: Boolean? = null

    override fun onCreate() {}

    override fun onDataSetChanged() {
        val widgetData = HomeWidgetPlugin.getData(context)
        tasks = readTodayWidgetData(widgetData).tasks
        isDark = manualDarkTheme(
            widgetData.getString(TODAY_WIDGET_THEME_MODE_KEY, TODAY_WIDGET_SYSTEM_THEME_MODE),
        )
    }

    override fun onDestroy() {
        tasks = emptyList()
    }

    override fun getCount(): Int = tasks.size

    override fun getViewAt(position: Int): RemoteViews {
        val task = tasks[position]
        val views = RemoteViews(context.packageName, R.layout.today_tasks_widget_item)
        views.setTextViewText(
            R.id.today_tasks_widget_item_title,
            "${task.timeLabel}  ${task.title}",
        )

        isDark?.let { dark ->
            val primaryText = if (dark) {
                R.color.today_widget_dark_primary_text
            } else {
                R.color.today_widget_light_primary_text
            }
            val accent = if (dark) {
                R.color.today_widget_dark_accent
            } else {
                R.color.today_widget_light_accent
            }
            views.setTextColor(
                R.id.today_tasks_widget_item_title,
                ContextCompat.getColor(context, primaryText),
            )
            views.setTextColor(
                R.id.today_tasks_widget_item_complete,
                ContextCompat.getColor(context, accent),
            )
        }

        if (task.id.isBlank()) {
            views.setViewVisibility(R.id.today_tasks_widget_item_complete, View.GONE)
        } else {
            val completeUri = Uri.Builder()
                .scheme("cadence-tasks")
                .authority("complete")
                .appendQueryParameter("itemId", task.id)
                .build()
            views.setOnClickFillInIntent(
                R.id.today_tasks_widget_item_complete,
                Intent().setData(completeUri),
            )
        }
        return views
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 1

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = false
}
