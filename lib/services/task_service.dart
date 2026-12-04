import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/schedule.dart';
import '../models/schedule_class.dart';
import '../models/task.dart';

class TaskService {
  TaskService(this._client);

  final SupabaseClient _client;

  User get _user {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Inicia sesión para acceder a tus datos.');
    }
    return user;
  }

  String get _userId => _user.id;

  String get _memberName {
    final user = _user;
    final metadataName = user.userMetadata?['full_name'] as String?;
    if (metadataName != null && metadataName.trim().isNotEmpty) {
      return metadataName.trim();
    }
    final emailName = user.email?.split('@').first;
    if (emailName != null && emailName.isNotEmpty) return emailName;
    return 'Usuario ${user.id.substring(0, min(6, user.id.length))}';
  }

  Future<List<ScheduleClass>> loadClasses() async {
    final memberships = await _client
        .from('class_members')
        .select('class_id, access_code, schedule')
        .eq('user_id', _userId);
    if (memberships.isEmpty) return [];

    final classIds = memberships
        .map((membership) => membership['class_id'] as String)
        .toList();
    final classes =
        await _client.from('classes').select().inFilter('id', classIds);
    final classesById = {
      for (final classData in classes)
        classData['id'] as String: Map<String, dynamic>.from(classData),
    };

    return memberships.map((membership) {
      final classId = membership['class_id'] as String;
      final classData = classesById[classId];
      if (classData == null) {
        throw StateError('No se ha encontrado la clase $classId.');
      }
      final schedule = membership['schedule'];
      final memberSchedule =
          schedule is Map ? Map<String, dynamic>.from(schedule) : null;
      return ScheduleClass.fromMap({
        ...classData,
        ...?memberSchedule,
        'access_code': membership['access_code'] ?? '',
      });
    }).toList();
  }

  Future<String> createClass(
    String name,
    String accessCode, {
    ScheduleClass? scheduleTemplate,
  }) async {
    final normalizedCode = _normalizeAccessCode(accessCode);
    if (!_validAccessCode.hasMatch(normalizedCode)) {
      throw ArgumentError(
          'El código debe tener entre 6 y 12 letras o números.');
    }
    try {
      final id = await _client.rpc('create_class', params: {
        'p_name': name.trim(),
        'p_access_code': normalizedCode,
        'p_has_schedule': scheduleTemplate?.hasSchedule ?? false,
        'p_subjects': scheduleTemplate?.subjects
                .map((subject) => subject.toMap())
                .toList() ??
            <Map<String, dynamic>>[],
        'p_cells': scheduleTemplate?.cells ?? <String, String>{},
        'p_times': scheduleTemplate?.times ?? classTimes,
      });
      return id as String;
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        throw StateError('Ese código ya está en uso. Elige otro.');
      }
      rethrow;
    }
  }

  Future<String> joinClass(String accessCode) async {
    final normalizedCode = _normalizeAccessCode(accessCode);
    if (!_validAccessCode.hasMatch(normalizedCode)) {
      throw ArgumentError(
          'El código debe tener entre 6 y 12 letras o números.');
    }
    return await _client.rpc('join_class_by_code', params: {
      'p_access_code': normalizedCode,
      'p_display_name': _memberName,
    }) as String;
  }

  Future<void> renameClass(String classId, String name) async {
    await _client
        .from('classes')
        .update({'name': name.trim()}).eq('id', classId);
  }

  Future<void> deleteClass(String classId) async {
    await _client
        .from('class_members')
        .delete()
        .eq('class_id', classId)
        .eq('user_id', _userId);
  }

  Future<List<ClassMember>> loadClassMembers(String classId) async {
    final rows = await _client
        .from('class_members')
        .select('user_id, display_name')
        .eq('class_id', classId)
        .order('display_name');
    return rows
        .map((row) => ClassMember(
              id: row['user_id'] as String,
              name: row['display_name'] as String? ??
                  'Usuario ${(row['user_id'] as String).substring(0, 6)}',
            ))
        .toList();
  }

  Future<List<TaskItem>> loadMemberTasks({
    required String classId,
    required String memberId,
  }) async {
    final rows = await _client
        .from('tasks')
        .select()
        .eq('schedule_id', classId)
        .eq('user_id', memberId);
    return rows.map((row) => TaskItem.fromMap(row)).toList();
  }

  Future<List<ReminderItem>> loadMemberReminders({
    required String classId,
    required String memberId,
  }) async {
    final rows = await _client
        .from('reminders')
        .select()
        .eq('schedule_id', classId)
        .eq('user_id', memberId);
    return rows.map((row) => ReminderItem.fromMap(row)).toList();
  }

  Future<void> createSchedule(String classId) async {
    final classItem = await _loadScheduleClass(classId);
    await _savePersonalSchedule(
      classId,
      hasSchedule: true,
      subjects: classItem.subjects,
      cells: classItem.cells,
      times: classItem.times,
    );
  }

  Future<ScheduleClass> _loadScheduleClass(String classId) async {
    for (final classItem in await loadClasses()) {
      if (classItem.id == classId) return classItem;
    }
    throw StateError('No se ha encontrado la clase seleccionada.');
  }

  Future<void> _savePersonalSchedule(
    String classId, {
    required bool hasSchedule,
    required List<ClassSubject> subjects,
    required Map<String, String> cells,
    required List<String> times,
  }) async {
    await _client
        .from('class_members')
        .update({
          'schedule': {
            'has_schedule': hasSchedule,
            'subjects': subjects.map((subject) => subject.toMap()).toList(),
            'cells': cells,
            'times': times,
          },
        })
        .eq('class_id', classId)
        .eq('user_id', _userId);
  }

  String _normalizeAccessCode(String value) => value.trim().toUpperCase();

  static final _validAccessCode = RegExp(r'^[A-Z0-9]{6,12}$');
  static final _random = Random.secure();

  String _newSubjectId() =>
      List.generate(20, (_) => _random.nextInt(16).toRadixString(16)).join();

  Future<String> saveSubject({
    required String classId,
    required String name,
    required String teacher,
    required String color,
  }) async {
    final classItem = await _loadScheduleClass(classId);
    final subjectId = _newSubjectId();
    await _savePersonalSchedule(
      classId,
      hasSchedule: classItem.hasSchedule,
      subjects: [
        ...classItem.subjects,
        ClassSubject(
          id: subjectId,
          name: name,
          teacher: teacher,
          color: color,
        ),
      ],
      cells: classItem.cells,
      times: classItem.times,
    );
    return subjectId;
  }

  Future<void> updateSubject({
    required String classId,
    required String subjectId,
    required String name,
    required String teacher,
    required String color,
  }) async {
    final classItem = await _loadScheduleClass(classId);
    if (!classItem.subjects.any((subject) => subject.id == subjectId)) {
      throw StateError('No se ha encontrado la asignatura.');
    }
    final subjects = classItem.subjects
        .map((subject) => subject.id == subjectId
            ? ClassSubject(
                id: subject.id,
                name: name,
                teacher: teacher,
                color: color,
              )
            : subject)
        .toList();
    await _savePersonalSchedule(
      classId,
      hasSchedule: classItem.hasSchedule,
      subjects: subjects,
      cells: classItem.cells,
      times: classItem.times,
    );
  }

  Future<void> setScheduleCell({
    required String classId,
    required String day,
    required int period,
    required String? subjectId,
  }) async {
    final classItem = await _loadScheduleClass(classId);
    final cells = Map<String, String>.from(classItem.cells);
    final key = '${day}_$period';
    if (subjectId == null) {
      cells.remove(key);
    } else {
      cells[key] = subjectId;
    }
    await _savePersonalSchedule(
      classId,
      hasSchedule: classItem.hasSchedule,
      subjects: classItem.subjects,
      cells: cells,
      times: classItem.times,
    );
  }

  Future<void> moveScheduleCell({
    required String classId,
    required String fromDay,
    required int fromPeriod,
    required String toDay,
    required int toPeriod,
    required String subjectId,
    required String? destinationSubjectId,
  }) async {
    final classItem = await _loadScheduleClass(classId);
    final cells = Map<String, String>.from(classItem.cells);
    final fromKey = '${fromDay}_$fromPeriod';
    final toKey = '${toDay}_$toPeriod';
    if (destinationSubjectId == null) {
      cells.remove(fromKey);
    } else {
      cells[fromKey] = destinationSubjectId;
    }
    cells[toKey] = subjectId;
    await _savePersonalSchedule(
      classId,
      hasSchedule: classItem.hasSchedule,
      subjects: classItem.subjects,
      cells: cells,
      times: classItem.times,
    );
  }

  Future<void> updateScheduleTimes({
    required String classId,
    required List<String> times,
  }) async {
    if (times.length != classTimes.length) {
      throw ArgumentError('El horario debe tener ${classTimes.length} tramos.');
    }
    final classItem = await _loadScheduleClass(classId);
    await _savePersonalSchedule(
      classId,
      hasSchedule: classItem.hasSchedule,
      subjects: classItem.subjects,
      cells: classItem.cells,
      times: times,
    );
  }

  Future<List<TaskItem>> loadTasks() async {
    final rows = await _client
        .from('tasks')
        .select()
        .eq('user_id', _userId)
        .order('created_at', ascending: false);
    return rows.map((row) => TaskItem.fromMap(row)).toList();
  }

  Future<List<ReminderItem>> loadReminders() async {
    final rows = await _client
        .from('reminders')
        .select()
        .eq('user_id', _userId)
        .order('created_at', ascending: false);
    return rows.map((row) => ReminderItem.fromMap(row)).toList();
  }

  Future<String> saveTask({
    String? id,
    required String day,
    required String subject,
    required String message,
    required String color,
    required DateTime weekStart,
    required bool isExam,
    String? scheduleId,
  }) async {
    final values = <String, dynamic>{
      'day': day,
      'subject': subject,
      'message': message,
      'color': color,
      'week_start': dateKey(weekStart),
      'is_exam': isExam,
    };
    if (scheduleId != null) values['schedule_id'] = scheduleId;
    if (id == null) {
      values['user_id'] = _userId;
      values['completed'] = false;
      final row =
          await _client.from('tasks').insert(values).select('id').single();
      return row['id'] as String;
    }
    await _client
        .from('tasks')
        .update(values)
        .eq('id', id)
        .eq('user_id', _userId);
    return id;
  }

  Future<void> setTaskCompleted(String id, bool completed) async {
    await _client
        .from('tasks')
        .update({'completed': completed})
        .eq('id', id)
        .eq('user_id', _userId);
  }

  Future<void> deleteTask(String id) async {
    await _client.from('tasks').delete().eq('id', id).eq('user_id', _userId);
  }

  Future<void> saveReminder({
    String? id,
    required String subject,
    required String message,
    String? scheduleId,
  }) async {
    final values = <String, dynamic>{
      'subject': subject,
      'message': message,
    };
    if (scheduleId != null) values['schedule_id'] = scheduleId;
    if (id == null) {
      values['user_id'] = _userId;
      values['completed'] = false;
      await _client.from('reminders').insert(values);
      return;
    }
    await _client
        .from('reminders')
        .update(values)
        .eq('id', id)
        .eq('user_id', _userId);
  }

  Future<void> setReminderCompleted(String id, bool completed) async {
    await _client
        .from('reminders')
        .update({'completed': completed})
        .eq('id', id)
        .eq('user_id', _userId);
  }

  Future<void> deleteReminder(String id) async {
    await _client
        .from('reminders')
        .delete()
        .eq('id', id)
        .eq('user_id', _userId);
  }
}
