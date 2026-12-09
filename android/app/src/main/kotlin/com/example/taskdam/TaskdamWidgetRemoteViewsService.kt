package com.example.taskdam

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.widget.RemoteViews
import android.widget.RemoteViewsService

class TaskdamWidgetRemoteViewsService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        TaskdamWidgetRemoteViewsFactory(applicationContext, intent)

    companion object {
        const val EXTRA_MODE = "taskdam_widget_collection_mode"
    }
}

private class TaskdamWidgetRemoteViewsFactory(
    private val context: android.content.Context,
    intent: Intent
) : RemoteViewsService.RemoteViewsFactory {
    private val mode = intent.getStringExtra(TaskdamWidgetRemoteViewsService.EXTRA_MODE)
        ?: "tasks"
    private val widgetId =
        intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
    private var tasks = emptyList<org.json.JSONObject>()

    override fun onCreate() {
        onDataSetChanged()
    }

    override fun onDataSetChanged() {
        tasks = TaskdamWidgetRenderer.taskEvents(context)
    }

    override fun onDestroy() {
        tasks = emptyList()
    }

    override fun getCount(): Int = if (mode == "combined") 2 else tasks.size

    override fun getViewAt(position: Int): RemoteViews {
        if (mode == "combined") return combinedPage(position)
        val task = tasks[position]
        val row = RemoteViews(context.packageName, R.layout.taskdam_widget_task_row)
        row.setTextViewText(
            R.id.widget_task_title,
            listOf(
                task.optString("title"),
                task.optString("kind").lowercase()
            ).filter { it.isNotBlank() }.joinToString(" · ")
        )
        val detail = task.optString("detail")
        row.setTextViewText(
            R.id.widget_task_detail,
            if (detail.isBlank()) "Sin descripción" else detail
        )
        row.setTextViewText(
            R.id.widget_task_date,
            TaskdamWidgetRenderer.formatTaskDate(task.optLong("timestamp"))
        )
        return row
    }

    private fun combinedPage(position: Int): RemoteViews {
        val page = RemoteViews(
            context.packageName,
            R.layout.taskdam_widget_combined_page
        )
        val isSchedule = position == 0
        if (isSchedule) {
            val schedule = TaskdamWidgetRenderer.schedule(context)
            page.setTextViewText(
                R.id.widget_combined_page_title,
                schedule?.optString("name") ?: "Horario semanal"
            )
            page.setTextViewText(
                R.id.widget_combined_page_content,
                schedule?.let(TaskdamWidgetRenderer::formatSchedule)
                    ?: "Abre TaskDAM para cargar tu horario."
            )
            page.setOnClickPendingIntent(
                R.id.widget_combined_page_root,
                shortcutIntent("schedule", widgetId * 2)
            )
        } else {
            page.setTextViewText(
                R.id.widget_combined_page_title,
                "Actividades · próximos 7 días"
            )
            page.setTextViewText(
                R.id.widget_combined_page_content,
                TaskdamWidgetRenderer.formatTaskList(tasks)
            )
            page.setOnClickPendingIntent(
                R.id.widget_combined_page_root,
                shortcutIntent("tasks", widgetId * 2 + 1)
            )
        }
        return page
    }

    private fun shortcutIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .putExtra(TaskdamWidgetProvider.ACTION_EXTRA, action)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 1

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = true
}
