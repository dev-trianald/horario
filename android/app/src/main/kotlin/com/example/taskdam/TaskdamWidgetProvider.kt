package com.example.taskdam

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

class TaskdamWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        appWidgetIds.forEach { id ->
            appWidgetManager.updateAppWidget(id, createViews(context))
        }
    }

    companion object {
        const val ACTION_EXTRA = "taskdam_widget_action"
        private const val PREFERENCES_NAME = "FlutterSharedPreferences"
        private const val EVENTS_KEY = "flutter.taskdam_widget_events_v1"

        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, TaskdamWidgetProvider::class.java)
            val widgetIds = manager.getAppWidgetIds(component)
            if (widgetIds.isNotEmpty()) {
                TaskdamWidgetProvider().onUpdate(context, manager, widgetIds)
            }
        }

        private fun createViews(context: Context): RemoteViews {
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

        private fun nextEvent(context: Context): JSONObject? {
            val preferences = context.getSharedPreferences(
                PREFERENCES_NAME,
                Context.MODE_PRIVATE
            )
            val encoded = preferences.getString(EVENTS_KEY, null) ?: return null
            val events = JSONArray(encoded)
            val now = System.currentTimeMillis()
            var overdue: JSONObject? = null
            var upcoming: JSONObject? = null

            for (index in 0 until events.length()) {
                val event = events.optJSONObject(index) ?: continue
                val timestamp = event.optLong("timestamp")
                if (event.optBoolean("overdue")) {
                    if (overdue == null ||
                        timestamp < overdue.optLong("timestamp")
                    ) {
                        overdue = event
                    }
                } else if (timestamp >= now &&
                    (upcoming == null ||
                        timestamp < upcoming.optLong("timestamp"))
                ) {
                    upcoming = event
                }
            }
            return overdue ?: upcoming
        }

        private fun formatEventTime(timestamp: Long, overdue: Boolean): String {
            val eventDate = Calendar.getInstance().apply {
                timeInMillis = timestamp
            }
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
                else -> SimpleDateFormat("EEE d MMM", Locale("es", "ES"))
                    .format(Date(timestamp))
                    .replaceFirstChar { it.uppercase(Locale("es", "ES")) }
            }
            return if (overdue) "Vencida · $day" else "$day · $time"
        }

        private fun activityIntent(
            context: Context,
            action: String? = null,
            requestCode: Int
        ): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (action != null) intent.putExtra(ACTION_EXTRA, action)
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
    }
}
