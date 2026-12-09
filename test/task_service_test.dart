import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskdam/data/schedule.dart';
import 'package:taskdam/models/schedule_class.dart';
import 'package:taskdam/services/task_service.dart';

import 'support/memory_supabase.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('schedule is complete only when all thirty cells are assigned', () {
    const subject = ClassSubject(
      id: 'subject-a',
      name: 'Programación',
      teacher: 'Lucía',
      color: '#2787A0',
    );
    final cells = {
      for (final day in weekdays)
        for (var period = 0; period < 6; period++) '${day}_$period': subject.id,
    };
    final completeClass = ScheduleClass(
      id: 'class-a',
      name: '2º DAM',
      hasSchedule: true,
      subjects: const [subject],
      cells: cells,
    );
    expect(completeClass.isComplete, isTrue);

    final incompleteCells = Map<String, String>.from(cells)
      ..remove('Miércoles_2');
    final incompleteClass = ScheduleClass(
      id: completeClass.id,
      name: completeClass.name,
      hasSchedule: true,
      subjects: completeClass.subjects,
      cells: incompleteCells,
    );
    expect(incompleteClass.isComplete, isFalse);
  });

  test('stores tasks with the signed-in Supabase user', () async {
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'student-a',
      email: 'student@example.com',
    );
    final service = TaskService(client);

    await service.saveTask(
      day: 'Lunes',
      subject: 'IP2',
      message: 'Preparar la práctica',
      color: '#59666A',
      weekStart: DateTime(2026, 9, 28),
      isExam: false,
      scheduleId: 'dam-2',
    );

    final tasks = await service.loadTasks();
    expect(tasks, hasLength(1));
    expect(tasks.single.subject, 'IP2');
    expect(tasks.single.weekStart, DateTime(2026, 9, 28));
    expect(tasks.single.scheduleId, 'dam-2');
    expect(
      backend.rows('tasks', where: {'user_id': 'student-b'}),
      isEmpty,
    );
  });

  test('keeps imported personal schedules editable', () async {
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'student-a',
      email: 'student@example.com',
    );
    backend.seed('classes', {
      'id': 'legacy-class',
      'name': 'Horario anterior',
      'access_code': null,
      'owner_id': 'student-a',
      'has_schedule': false,
      'subjects': <Map<String, dynamic>>[],
      'cells': <String, String>{},
      'times': classTimes,
      'created_at': DateTime(2025, 9, 1).toIso8601String(),
    });
    backend.seed('class_members', {
      'class_id': 'legacy-class',
      'user_id': 'student-a',
      'access_code': null,
      'schedule': null,
      'created_at': DateTime(2025, 9, 1).toIso8601String(),
    });
    final service = TaskService(client);

    expect((await service.loadClasses()).single.name, 'Horario anterior');
    await service.createSchedule('legacy-class');
    await service.renameClass('legacy-class', 'Horario actualizado');

    expect(backend.row('classes', id: 'legacy-class')?['name'],
        'Horario actualizado');
    expect(backend.rows('class_members').single['schedule']['has_schedule'],
        isTrue);
  });

  test('creates a class schedule and moves or clears its cells', () async {
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'student-a',
      email: 'student@example.com',
    );
    final service = TaskService(client);

    final classId = await service.createClass('2º DAM', 'DAM2026');
    expect((await service.loadClasses()).single.hasSchedule, isFalse);
    await service.renameClass(classId, '2º DAM tarde');
    expect((await service.loadClasses()).single.name, '2º DAM tarde');

    await service.createSchedule(classId);
    final subjectId = await service.saveSubject(
      classId: classId,
      name: 'Programación',
      teacher: 'Lucía',
      color: '#2787A0',
    );
    final secondSubjectId = await service.saveSubject(
      classId: classId,
      name: 'Bases de datos',
      teacher: 'Marcos',
      color: '#59666A',
    );
    await service.setScheduleCell(
      classId: classId,
      day: 'Lunes',
      period: 0,
      subjectId: subjectId,
    );
    await service.setScheduleCell(
      classId: classId,
      day: 'Martes',
      period: 2,
      subjectId: secondSubjectId,
    );

    await service.moveScheduleCell(
      classId: classId,
      fromDay: 'Lunes',
      fromPeriod: 0,
      toDay: 'Martes',
      toPeriod: 2,
      subjectId: subjectId,
      destinationSubjectId: secondSubjectId,
    );
    var savedClass = (await service.loadClasses()).single;
    expect(savedClass.hasSchedule, isTrue);
    expect(savedClass.subjects, hasLength(2));
    expect(savedClass.cells['Lunes_0'], secondSubjectId);
    expect(savedClass.cells['Martes_2'], subjectId);

    await service.moveScheduleCell(
      classId: classId,
      fromDay: 'Lunes',
      fromPeriod: 0,
      toDay: 'Miércoles',
      toPeriod: 1,
      subjectId: secondSubjectId,
      destinationSubjectId: null,
    );
    savedClass = (await service.loadClasses()).single;
    expect(savedClass.cells.containsKey('Lunes_0'), isFalse);
    expect(savedClass.cells['Miércoles_1'], secondSubjectId);

    await service.setScheduleCell(
      classId: classId,
      day: 'Miércoles',
      period: 1,
      subjectId: null,
    );
    await service.setScheduleCell(
      classId: classId,
      day: 'Martes',
      period: 2,
      subjectId: null,
    );
    expect((await service.loadClasses()).single.cells, isEmpty);
  });

  test('creates a new class with a copy of an existing schedule', () async {
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'student-a',
      email: 'student@example.com',
    );
    final service = TaskService(client);
    final originalId = await service.createClass('Horario original', 'ORIGEN');
    await service.createSchedule(originalId);
    final subjectId = await service.saveSubject(
      classId: originalId,
      name: 'Programación',
      teacher: 'Lucía',
      color: '#2787A0',
    );
    await service.setScheduleCell(
      classId: originalId,
      day: 'Lunes',
      period: 0,
      subjectId: subjectId,
    );
    final original = (await service.loadClasses()).single;

    final copiedId = await service.createClass(
      'Horario copiado',
      'COPIADO',
      scheduleTemplate: original,
    );
    final classes = await service.loadClasses();
    final copied = classes.singleWhere((item) => item.id == copiedId);

    expect(copied.id, isNot(original.id));
    expect(copied.name, 'Horario copiado');
    expect(copied.hasSchedule, isTrue);
    expect(copied.subjects.single.name, 'Programación');
    expect(copied.cells['Lunes_0'], subjectId);
  });

  test('leaves a class without deleting shared data', () async {
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'student-a',
      email: 'student@example.com',
    );
    final service = TaskService(client);
    final classId = await service.createClass('2º DAM', 'DAM2026');

    await service.deleteClass(classId);

    expect(await service.loadClasses(), isEmpty);
    expect(backend.row('classes', id: classId), isNotNull);
  });

  test('shares member tasks while keeping each member own task list private',
      () async {
    final backend = MemorySupabase();
    final creator = TaskService(await backend.clientFor(
      uid: 'creator',
      email: 'creator@example.com',
    ));
    final classId = await creator.createClass('2º DAM', 'DAM2026');
    await creator.createSchedule(classId);
    final subjectId = await creator.saveSubject(
      classId: classId,
      name: 'Programación',
      teacher: 'Lucía',
      color: '#2787A0',
    );
    await creator.setScheduleCell(
      classId: classId,
      day: 'Lunes',
      period: 0,
      subjectId: subjectId,
    );
    await creator.saveTask(
      day: 'Lunes',
      subject: 'Programación',
      message: 'Solo para mí',
      color: '#2787A0',
      weekStart: DateTime(2026, 9, 28),
      isExam: false,
      scheduleId: classId,
    );
    await creator.saveReminder(
      subject: 'Programación',
      message: 'Traer el portátil',
      scheduleId: classId,
    );

    final student = TaskService(await backend.clientFor(
      uid: 'student',
      email: 'student@example.com',
    ));
    expect(await student.joinClass(' dam2026 '), classId);
    final joinedClass = (await student.loadClasses()).single;
    expect(joinedClass.name, '2º DAM');
    expect(joinedClass.cells, isEmpty);
    expect(await student.loadTasks(), isEmpty);
    expect(
      (await student.loadClassMembers(classId)).map((member) => member.id),
      containsAll(['creator', 'student']),
    );
    expect(
      (await student.loadMemberTasks(classId: classId, memberId: 'creator'))
          .single
          .message,
      'Solo para mí',
    );
    expect(
      (await student.loadMemberReminders(classId: classId, memberId: 'creator'))
          .single
          .message,
      'Traer el portátil',
    );
    expect(
      await student.loadMemberReminders(
          classId: 'another-class', memberId: 'creator'),
      isEmpty,
    );
    expect(
      await student.loadMemberTasks(
          classId: 'another-class', memberId: 'creator'),
      isEmpty,
    );

    await student.saveTask(
      day: 'Martes',
      subject: 'Programación',
      message: 'Tarea privada',
      color: '#2787A0',
      weekStart: DateTime(2026, 9, 28),
      isExam: false,
      scheduleId: classId,
    );
    expect((await creator.loadTasks()).single.message, 'Solo para mí');
    expect((await student.loadTasks()).single.message, 'Tarea privada');
  });

  test('loads the class creator as a member', () async {
    final backend = MemorySupabase();
    final service = TaskService(await backend.clientFor(
      uid: 'existing-user',
      email: 'existing@example.com',
    ));
    final classId = await service.createClass('2º DAM', 'DAM2026');

    final members = await service.loadClassMembers(classId);

    expect(members.map((member) => member.id), contains('existing-user'));
  });

  test('rejects duplicate class access codes', () async {
    final service = TaskService(await MemorySupabase().clientFor(
      uid: 'student-a',
      email: 'student@example.com',
    ));
    await service.createClass('2º DAM', 'DAM2026');

    await expectLater(
      service.createClass('Otra clase', 'dam2026'),
      throwsA(isA<StateError>()),
    );
  });

  test('creates and completes reminders in Supabase', () async {
    final service = TaskService(await MemorySupabase().clientFor(
      uid: 'student-a',
      email: 'student@example.com',
    ));

    await service.saveReminder(subject: 'PSP', message: 'Repasar sockets');
    var reminders = await service.loadReminders();
    expect(reminders, hasLength(1));
    expect(reminders.single.completed, isFalse);

    await service.setReminderCompleted(reminders.single.id, true);
    reminders = await service.loadReminders();
    expect(reminders.single.completed, isTrue);
  });

  test('saves task and reminder edits locally and syncs them after reconnect',
      () async {
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'offline-student',
      email: 'offline@example.com',
    );
    final service = TaskService(client);
    final taskId = await service.saveTask(
      day: 'Lunes',
      subject: 'IP2',
      message: 'Versión inicial',
      color: '#2787A0',
      weekStart: DateTime(2026, 12, 7),
      isExam: false,
    );
    await service.loadTasks();
    await service.loadReminders();

    backend.isOffline = true;
    await service.saveTask(
      id: taskId,
      day: 'Lunes',
      subject: 'IP2',
      message: 'Cambio local',
      color: '#2787A0',
      weekStart: DateTime(2026, 12, 7),
      isExam: false,
    );
    await service.saveReminder(
      subject: 'PSP',
      message: 'Recordatorio local',
    );
    final beforeReminderCompletion = await service.loadOfflineData();
    final reminderId = beforeReminderCompletion!.reminders.single.id;
    await service.setReminderCompleted(reminderId, true);

    final offlineData = await service.loadOfflineData();
    expect(offlineData?.tasks.single.message, 'Cambio local');
    expect(offlineData?.reminders.single.message, 'Recordatorio local');
    expect(offlineData?.reminders.single.completed, isTrue);
    expect(offlineData?.pendingMutationCount, 2);

    backend.isOffline = false;
    backend.update(
      'tasks',
      id: taskId,
      values: {'message': 'Cambio desde otro dispositivo'},
    );

    final conflicts = await service.syncPendingChanges();
    expect(conflicts, hasLength(1));
    expect(conflicts.single.serverRow?['message'],
        'Cambio desde otro dispositivo');
    expect(await service.pendingOfflineMutationCount(), 1);

    await service.resolveOfflineConflict(
      conflicts.single,
      keepLocal: false,
    );
    final resolvedData = await service.loadOfflineData();
    expect(
      resolvedData?.tasks.single.message,
      'Cambio desde otro dispositivo',
    );
    expect(resolvedData?.pendingMutationCount, 0);
    expect(
      backend.row('reminders', id: reminderId)?['completed'],
      isTrue,
    );
  });

  test('can keep a local edit after resolving a server conflict', () async {
    final backend = MemorySupabase();
    final service = TaskService(await backend.clientFor(
      uid: 'offline-student',
      email: 'offline@example.com',
    ));
    final taskId = await service.saveTask(
      day: 'Lunes',
      subject: 'IP2',
      message: 'Versión inicial',
      color: '#2787A0',
      weekStart: DateTime(2026, 12, 7),
      isExam: false,
    );

    backend.isOffline = true;
    await service.saveTask(
      id: taskId,
      day: 'Lunes',
      subject: 'IP2',
      message: 'Cambio local',
      color: '#2787A0',
      weekStart: DateTime(2026, 12, 7),
      isExam: false,
    );
    backend.isOffline = false;
    backend.update(
      'tasks',
      id: taskId,
      values: {'message': 'Cambio desde otro dispositivo'},
    );

    final conflicts = await service.syncPendingChanges();
    expect(conflicts, hasLength(1));
    await service.resolveOfflineConflict(
      conflicts.single,
      keepLocal: true,
    );

    expect(backend.row('tasks', id: taskId)?['message'], 'Cambio local');
    expect(await service.pendingOfflineMutationCount(), 0);
  });

  test('queues task deletion while offline and applies it after reconnect',
      () async {
    final backend = MemorySupabase();
    final service = TaskService(await backend.clientFor(
      uid: 'offline-delete-student',
      email: 'offline@example.com',
    ));
    final taskId = await service.saveTask(
      day: 'Lunes',
      subject: 'IP2',
      message: 'Eliminar sin conexión',
      color: '#2787A0',
      weekStart: DateTime(2026, 12, 7),
      isExam: false,
    );
    backend.isOffline = true;

    await service.deleteTask(taskId);

    expect(await service.pendingOfflineMutationCount(), 1);
    expect((await service.loadOfflineData())?.tasks, isEmpty);
    backend.isOffline = false;
    expect(await service.syncPendingChanges(), isEmpty);
    expect(backend.row('tasks', id: taskId), isNull);
    expect(await service.pendingOfflineMutationCount(), 0);
  });

  test('keeps task and reminder class links when edits omit a schedule id',
      () async {
    final backend = MemorySupabase();
    final service = TaskService(await backend.clientFor(
      uid: 'student-a',
      email: 'student@example.com',
    ));
    final classId = await service.createClass('2º DAM', 'DAM2026');
    final taskId = await service.saveTask(
      day: 'Lunes',
      subject: 'IP2',
      message: 'Preparar la práctica',
      color: '#59666A',
      weekStart: DateTime(2026, 9, 28),
      isExam: false,
      scheduleId: classId,
    );
    await service.saveTask(
      id: taskId,
      day: 'Lunes',
      subject: 'IP2',
      message: 'Práctica actualizada',
      color: '#59666A',
      weekStart: DateTime(2026, 9, 28),
      isExam: false,
    );
    await service.saveReminder(
      subject: 'IP2',
      message: 'Repasar sockets',
      scheduleId: classId,
    );
    final reminder = (await service.loadReminders()).single;
    await service.saveReminder(
      id: reminder.id,
      subject: 'IP2',
      message: 'Repasar sockets actualizado',
    );

    expect(backend.row('tasks', id: taskId)?['schedule_id'], classId);
    expect(backend.row('reminders', id: reminder.id)?['schedule_id'], classId);
  });
}
