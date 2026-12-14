package com.example.taskdam

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

abstract class TaskdamBaseWidgetProvider : AppWidgetProvider() {
    protected abstract val widgetMode: String

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        appWidgetIds.forEach { id ->
            appWidgetManager.updateAppWidget(
                id,
                TaskdamWidgetRenderer.create(context, id, widgetMode)
            )
        }
        val collectionId = when (widgetMode) {
            "tasks" -> R.id.widget_task_list
            "combined" -> R.id.widget_combined_stack
            else -> null
        }
        if (collectionId != null) {
            appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetIds, collectionId)
        }
    }
}

class TaskdamWidgetProvider : TaskdamBaseWidgetProvider() {
    override val widgetMode = "upcoming"

    companion object {
        const val ACTION_EXTRA = "taskdam_widget_action"

        fun refreshAll(context: Context) {
            val providers = listOf(
                TaskdamWidgetProvider::class.java,
                TaskdamScheduleWidgetProvider::class.java,
                TaskdamTasksWidgetProvider::class.java,
                TaskdamCombinedWidgetProvider::class.java
            )
            val manager = AppWidgetManager.getInstance(context)
            providers.forEach { provider ->
                val component = ComponentName(context, provider)
                val ids = manager.getAppWidgetIds(component)
                if (ids.isNotEmpty()) {
                    context.sendBroadcast(
                        Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                            .setComponent(component)
                            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                    )
                }
            }
        }
    }
}

class TaskdamScheduleWidgetProvider : TaskdamBaseWidgetProvider() {
    override val widgetMode = "schedule"
}

class TaskdamTasksWidgetProvider : TaskdamBaseWidgetProvider() {
    override val widgetMode = "tasks"
}

class TaskdamCombinedWidgetProvider : TaskdamBaseWidgetProvider() {
    override val widgetMode = "combined"
}

internal object TaskdamWidgetRenderer {
    private const val PREFERENCES_NAME = "FlutterSharedPreferences"
    private const val EVENTS_KEY = "flutter.taskdam_widget_events_v1"
    private const val CLASSES_KEY = "flutter.taskdam_widget_classes_v1"

    fun create(context: Context, widgetId: Int, mode: String): RemoteViews =
        when (mode) {
            "schedule" -> createSchedule(context)
            "tasks" -> createTasks(context, widgetId)
            "combined" -> createCombined(context, widgetId)
            else -> createUpcoming(context)
        }

    private fun createUpcoming(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.taskdam_widget)
        val event = nextEvent(context)

        if (event == null) {
            views.setTextViewText(R.id.widget_event_title, "Sin próximas tareas")
            views.setTextViewText(
                R.id.widget_event_detail,
                "Tu horario aparecerá aquí."
            )
            views.setTextViewText(R.id.widget_event_when, "Todo al día")
        } else {
            views.setTextViewText(
                R.id.widget_event_title,
                event.optString("title", "Próxima actividad")
            )
            val kind = event.optString("kind", "")
            val detail = event.optString("detail", "")
            views.setTextViewText(
                R.id.widget_event_detail,
                listOf(kind, detail).filter { it.isNotBlank() }
                    .joinToString(" · ")
            )
            views.setTextViewText(
                R.id.widget_event_when,
                formatEventTime(
                    event.optLong("timestamp"),
                    event.optBoolean("overdue")
                )
            )
        }
        views.setOnClickPendingIntent(
            R.id.widget_root,
            activityIntent(context, requestCode = 0)
        )
        views.setOnClickPendingIntent(
            R.id.widget_schedule,
            activityIntent(context, "schedule", requestCode = 1)
        )
        views.setOnClickPendingIntent(
            R.id.widget_tasks,
            activityIntent(context, "tasks", requestCode = 2)
        )
        return views
    }

    private fun createSchedule(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.taskdam_schedule_widget)
        val schedule = schedule(context)
        views.setTextViewText(
            R.id.widget_schedule_name,
            schedule?.optString("name") ?: "Horario semanal"
        )
        val rowIds = listOf(
            R.id.widget_schedule_row_0,
            R.id.widget_schedule_row_1,
            R.id.widget_schedule_row_2,
            R.id.widget_schedule_row_3,
            R.id.widget_schedule_row_4,
            R.id.widget_schedule_row_5
        )
        if (schedule == null) {
            views.setTextViewText(R.id.widget_schedule_day, "Sin horario cargado")
            rowIds.forEachIndexed { index, id ->
                views.setViewVisibility(id, if (index == 0) android.view.View.VISIBLE else android.view.View.GONE)
                views.setTextViewText(id, "Abre TaskDAM para cargar tu horario")
                views.setInt(id, "setBackgroundColor", Color.parseColor("#263A3E"))
            }
        } else {
            val calendar = Calendar.getInstance()
            val dayIndex = calendar.get(Calendar.DAY_OF_WEEK) - Calendar.MONDAY
            val dayNames = listOf("Lunes", "Martes", "Miércoles", "Jueves", "Viernes")
            val shortNames = listOf("Lunes", "Martes", "Miércoles", "Jueves", "Viernes")
            val dayName = dayNames.getOrNull(if (dayIndex in 0..4) dayIndex else -1)
            val dayLabel = if (dayName == null) "Fin de semana" else shortNames[dayIndex]
            val dateLabel = SimpleDateFormat("EEEE d 'de' MMMM", Locale("es", "ES"))
                .format(Date())
                .replaceFirstChar { it.uppercase(Locale("es", "ES")) }
            views.setTextViewText(R.id.widget_schedule_day, "$dayLabel · $dateLabel")

            val times = schedule.optJSONArray("times") ?: JSONArray()
            val subjectRows = schedule.optJSONArray("subjects") ?: JSONArray()
            val subjects = mutableMapOf<String, JSONObject>()
            for (index in 0 until subjectRows.length()) {
                val subject = subjectRows.optJSONObject(index) ?: continue
                subjects[subject.optString("id")] = subject
            }
            val cells = schedule.optJSONObject("cells") ?: JSONObject()
            rowIds.forEachIndexed { period, id ->
                if (dayName == null || period >= times.length()) {
                    views.setViewVisibility(id, android.view.View.GONE)
                    return@forEachIndexed
                }
                views.setViewVisibility(id, android.view.View.VISIBLE)
                val subjectId = cells.optString("${dayName}_$period")
                val subject = subjects[subjectId]
                if (subject == null) {
                    views.setTextViewText(id, "${times.optString(period)}  ·  Libre")
                    views.setInt(id, "setBackgroundColor", Color.parseColor("#263A3E"))
                } else {
                    val name = subject.optString("name", "Asignatura")
                    val teacher = subject.optString("teacher")
                    val detail = if (teacher.isBlank()) name else "$name  ·  Prof. $teacher"
                    views.setTextViewText(id, "${times.optString(period)}  ·  $detail")
                    views.setInt(id, "setBackgroundColor", scheduleCardColor(subject.optString("color")))
                }
            }
        }
        views.setOnClickPendingIntent(
            R.id.widget_schedule_root,
            activityIntent(context, "schedule", requestCode = 3)
        )
        return views
    }

    private fun createTasks(context: Context, widgetId: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.taskdam_tasks_widget)
        val intent = collectionIntent(context, widgetId, "tasks")
        views.setRemoteAdapter(R.id.widget_task_list, intent)
        views.setEmptyView(R.id.widget_task_list, R.id.widget_tasks_empty)
        views.setOnClickPendingIntent(
            R.id.widget_tasks_open,
            activityIntent(context, "tasks", requestCode = 4)
        )
        return views
    }

    private fun createCombined(context: Context, widgetId: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.taskdam_combined_widget)
        val intent = collectionIntent(context, widgetId, "combined")
        views.setRemoteAdapter(R.id.widget_combined_stack, intent)
        views.setEmptyView(R.id.widget_combined_stack, R.id.widget_combined_empty)
        views.setOnClickPendingIntent(
            R.id.widget_combined_open,
            activityIntent(context, requestCode = 5)
        )
        return views
    }

    private fun collectionIntent(
        context: Context,
        widgetId: Int,
        mode: String
    ): Intent = Intent(context, TaskdamWidgetRemoteViewsService::class.java)
        .putExtra(TaskdamWidgetRemoteViewsService.EXTRA_MODE, mode)
        .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
        .setData(
            Uri.parse("taskdam-widget://$mode/$widgetId")
        )

    private fun nextEvent(context: Context): JSONObject? {
        val preferences = preferences(context)
        val encoded = preferences.getString(EVENTS_KEY, null) ?: return null
        val events = JSONArray(encoded)
        val now = System.currentTimeMillis()
        var upcoming: JSONObject? = null
        for (index in 0 until events.length()) {
            val event = events.optJSONObject(index) ?: continue
            val timestamp = event.optLong("timestamp")
            if (timestamp >= now &&
                (upcoming == null || timestamp < upcoming.optLong("timestamp"))
            ) {
                upcoming = event
            }
        }
        return upcoming
    }

    internal fun taskEvents(context: Context): List<JSONObject> {
        val encoded = preferences(context).getString(EVENTS_KEY, null) ?: return emptyList()
        val events = JSONArray(encoded)
        return (0 until events.length())
            .mapNotNull { events.optJSONObject(it) }
            .filter { it.optString("kind") != "Clase" }
            .sortedBy { it.optLong("timestamp") }
    }

    internal fun schedule(context: Context): JSONObject? {
        val encoded = preferences(context).getString(CLASSES_KEY, null) ?: return null
        val schedules = JSONArray(encoded)
        return (0 until schedules.length())
            .mapNotNull { schedules.optJSONObject(it) }
            .firstOrNull { it.optBoolean("has_schedule") }
    }

    internal fun formatSchedule(schedule: JSONObject): String {
        val times = schedule.optJSONArray("times") ?: JSONArray()
        val subjects = mutableMapOf<String, String>()
        val subjectRows = schedule.optJSONArray("subjects") ?: JSONArray()
        for (index in 0 until subjectRows.length()) {
            val subject = subjectRows.optJSONObject(index) ?: continue
            subjects[subject.optString("id")] = subject.optString("name")
        }
        val cells = schedule.optJSONObject("cells") ?: JSONObject()
        val timeLabels = (0 until times.length()).map { index ->
            times.optString(index).substringBefore('-').trim()
        }
        val output = StringBuilder()
        output.append(timeLabels.joinToString("  ") { it.replace(":00", "") })
        val days = listOf(
            "Lunes" to "Lun",
            "Martes" to "Mar",
            "Miércoles" to "Mié",
            "Jueves" to "Jue",
            "Viernes" to "Vie"
        )
        days.forEach { (day, shortDay) ->
            output.append('\n').append(shortDay).append("  ")
            output.append(
                (0 until minOf(times.length(), 6)).joinToString("  ") { period ->
                    val subjectId = cells.optString("${day}_$period")
                    abbreviate(subjects[subjectId].orEmpty())
                }
            )
        }
        return output.toString()
    }

    internal fun formatTaskList(events: List<JSONObject>, limit: Int = 6): String =
        events.take(limit).joinToString("\n") { event ->
            val subject = event.optString("title")
            val detail = event.optString("detail")
            val day = formatEventDate(event.optLong("timestamp"))
            listOf(day, subject, detail).filter { it.isNotBlank() }
                .joinToString(" · ")
        }.ifEmpty { "No hay tareas pendientes esta semana." }

    internal fun formatTaskDate(timestamp: Long): String =
        formatEventDate(timestamp)

    private fun abbreviate(subject: String): String = when {
        subject.isBlank() -> "—"
        subject.length <= 6 -> subject
        else -> subject.take(5)
    }

    private fun scheduleCardColor(hex: String): Int {
        val source = try {
            Color.parseColor(hex)
        } catch (_: IllegalArgumentException) {
            Color.parseColor("#46C4B2")
        }
        val base = Color.parseColor("#263A3E")
        return Color.rgb(
            (Color.red(source) * 0.72f + Color.red(base) * 0.28f).toInt(),
            (Color.green(source) * 0.72f + Color.green(base) * 0.28f).toInt(),
            (Color.blue(source) * 0.72f + Color.blue(base) * 0.28f).toInt()
        )
    }

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)

    private fun formatEventTime(timestamp: Long, overdue: Boolean): String {
        val eventDate = Calendar.getInstance().apply { timeInMillis = timestamp }
        val today = Calendar.getInstance()
        val eventDay = eventDate.clone() as Calendar
        val currentDay = today.clone() as Calendar
        eventDay.set(Calendar.HOUR_OF_DAY, 0)
        eventDay.set(Calendar.MINUTE, 0)
        eventDay.set(Calendar.SECOND, 0)
        eventDay.set(Calendar.MILLISECOND, 0)
        currentDay.set(Calendar.HOUR_OF_DAY, 0)
        currentDay.set(Calendar.MINUTE, 0)
        currentDay.set(Calendar.SECOND, 0)
        currentDay.set(Calendar.MILLISECOND, 0)
        val dayOffset = ((eventDay.timeInMillis - currentDay.timeInMillis) /
            (24 * 60 * 60 * 1000)).toInt()
        val time = SimpleDateFormat("HH:mm", Locale("es", "ES"))
            .format(Date(timestamp))
        val day = when (dayOffset) {
            0 -> "Hoy"
            1 -> "Mañana"
            else -> formatEventDate(timestamp)
        }
        return if (overdue) "Vencida · $day" else "$day · $time"
    }

    private fun formatEventDate(timestamp: Long): String =
        SimpleDateFormat("EEE d MMM", Locale("es", "ES"))
            .format(Date(timestamp))
            .replaceFirstChar { it.uppercase(Locale("es", "ES")) }

    private fun activityIntent(
        context: Context,
        action: String? = null,
        requestCode: Int
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (action != null) intent.putExtra(TaskdamWidgetProvider.ACTION_EXTRA, action)
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
