import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/schedule.dart';
import '../models/schedule_class.dart';
import '../models/task.dart';

const androidWidgetEventsPreferenceKey = 'taskdam_widget_events_v1';
const _widgetChannel = MethodChannel('taskdam/android_widget');

class AndroidWidgetEvent {
  const AndroidWidgetEvent({
    required this.timestamp,
    required this.kind,
    required this.title,
    required this.detail,
    this.isOverdue = false,
  });

  final int timestamp;
  final String kind;
  final String title;
  final String detail;
  final bool isOverdue;

  Map<String, dynamic> toMap() => {
        'timestamp': timestamp,
        'kind': kind,
        'title': title,
        'detail': detail,
        'overdue': isOverdue,
      };
}

List<AndroidWidgetEvent> buildAndroidWidgetEvents({
  required Iterable<ScheduleClass> classes,
  required Iterable<TaskItem> tasks,
  required DateTime now,
}) {
  final classList = classes.toList();
  final taskList = tasks.toList();
  final events = <AndroidWidgetEvent>[];
  final today = DateTime(now.year, now.month, now.day);

  for (var dayOffset = 0; dayOffset < 7; dayOffset++) {
    final date = DateTime(today.year, today.month, today.day + dayOffset);
    if (date.weekday > weekdays.length) continue;
    final day = weekdays[date.weekday - 1];

    for (final classItem in classList.where((item) => item.hasSchedule)) {
      for (var period = 0;
          period < classItem.times.length && period < 6;
          period++) {
        final subject =
            classItem.subjectById(classItem.cells['${day}_$period']);
        final startTime = _parseTime(classItem.times[period]);
        if (subject == null || startTime == null) continue;

        final startsAt = DateTime(
            date.year, date.month, date.day, startTime.$1, startTime.$2);
        if (!startsAt.isAfter(now)) continue;
        events.add(AndroidWidgetEvent(
          timestamp: startsAt.millisecondsSinceEpoch,
          kind: 'Clase',
          title: subject.name,
          detail: classItem.name,
        ));
      }
    }
  }

  final classesById = {
    for (final classItem in classList) classItem.id: classItem.name,
  };
  for (final task in taskList.where((item) => !item.completed)) {
    final weekdayIndex = calendarWeekdays.indexOf(task.day);
    if (weekdayIndex < 0) continue;
    final dueDate = mondayOf(task.weekStart).add(Duration(days: weekdayIndex));
    final dueAt = DateTime(dueDate.year, dueDate.month, dueDate.day, 23, 59);
    events.add(AndroidWidgetEvent(
      timestamp: dueAt.millisecondsSinceEpoch,
      kind: task.isExam ? 'Examen' : 'Entrega',
      title: task.subject,
      detail: task.message.isNotEmpty
          ? task.message
          : classesById[task.scheduleId] ?? '',
      isOverdue: dueDate.isBefore(today),
    ));
  }

  final overdueEvents = events.where((event) => event.isOverdue).toList()
    ..sort((first, second) => first.timestamp.compareTo(second.timestamp));
  final upcomingEvents = events.where((event) => !event.isOverdue).toList()
    ..sort((first, second) => first.timestamp.compareTo(second.timestamp));

  return [
    if (overdueEvents.isNotEmpty) overdueEvents.first,
    ...upcomingEvents.take(50),
  ];
}

class AndroidWidgetService {
  Future<void> update({
    required Iterable<ScheduleClass> classes,
    required Iterable<TaskItem> tasks,
    DateTime? now,
  }) async {
    if (!_isAndroid) return;
    final events = buildAndroidWidgetEvents(
      classes: classes,
      tasks: tasks,
      now: now ?? DateTime.now(),
    );
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      androidWidgetEventsPreferenceKey,
      jsonEncode(events.map((event) => event.toMap()).toList()),
    );
    if (!saved) {
      throw StateError('No se pudieron guardar los datos del widget.');
    }
    await _widgetChannel.invokeMethod<void>('refresh');
  }

  Future<void> clear() => update(
        classes: const [],
        tasks: const [],
      );

  Future<String?> consumeShortcut() {
    if (!_isAndroid) return Future.value(null);
    return _widgetChannel.invokeMethod<String>('consumeShortcut');
  }

  void setShortcutHandler(Future<void> Function(String action) handler) {
    if (!_isAndroid) return;
    _widgetChannel.setMethodCallHandler((call) async {
      final action = call.arguments;
      if (call.method != 'openShortcut' || action is! String) {
        throw MissingPluginException('Acción de widget desconocida.');
      }
      await handler(action);
    });
  }

  void clearShortcutHandler() {
    if (_isAndroid) {
      _widgetChannel.setMethodCallHandler(null);
    }
  }
}

bool get _isAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

(int, int)? _parseTime(String range) {
  final start = range.split('-').first.trim();
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(start);
  if (match == null) return null;
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) return null;
  return (hour, minute);
}
