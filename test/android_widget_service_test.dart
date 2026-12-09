import 'package:flutter_test/flutter_test.dart';
import 'package:taskdam/data/schedule.dart';
import 'package:taskdam/models/schedule_class.dart';
import 'package:taskdam/models/task.dart';
import 'package:taskdam/services/android_widget_service.dart';

void main() {
  test('puts the next class before later tasks due that day', () {
    final events = buildAndroidWidgetEvents(
      classes: const [
        ScheduleClass(
          id: 'class-a',
          name: '2º DAM',
          hasSchedule: true,
          subjects: [
            ClassSubject(
              id: 'programming',
              name: 'Programación',
              teacher: 'Ana',
              color: '#2787A0',
            ),
          ],
          cells: {'Miércoles_0': 'programming'},
        ),
      ],
      tasks: [
        TaskItem(
          id: 'task-a',
          day: 'Miércoles',
          subject: 'PMDM',
          message: 'Entregar práctica',
          color: '#2787A0',
          weekStart: mondayOf(DateTime(2026, 12, 9)),
          isExam: false,
          completed: false,
        ),
      ],
      now: DateTime(2026, 12, 9, 8),
    );

    expect(events.first.kind, 'Clase');
    expect(events.first.title, 'Programación');
    expect(events.first.timestamp,
        DateTime(2026, 12, 9, 8, 15).millisecondsSinceEpoch);
    expect(events.any((event) => event.kind == 'Entrega'), isTrue);
  });

  test('prioritizes the nearest overdue task and omits completed tasks', () {
    final events = buildAndroidWidgetEvents(
      classes: const [],
      tasks: [
        TaskItem(
          id: 'overdue',
          day: 'Lunes',
          subject: 'IP2',
          message: 'Práctica atrasada',
          color: '#2787A0',
          weekStart: DateTime(2026, 12, 7),
          isExam: true,
          completed: false,
        ),
        TaskItem(
          id: 'completed',
          day: 'Martes',
          subject: 'PSP',
          message: 'Ya entregada',
          color: '#2787A0',
          weekStart: DateTime(2026, 12, 7),
          isExam: false,
          completed: true,
        ),
      ],
      now: DateTime(2026, 12, 9, 10),
    );

    expect(events, hasLength(1));
    expect(events.single.title, 'IP2');
    expect(events.single.kind, 'Examen');
    expect(events.single.isOverdue, isTrue);
  });
}
