import 'dart:async';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/schedule.dart';
import '../models/schedule_class.dart';
import '../models/task.dart';
import 'offline_data_store.dart';

class CachedUserData {
  const CachedUserData({
    required this.classes,
    required this.tasks,
    required this.reminders,
    required this.pendingMutationCount,
  });

  final List<ScheduleClass> classes;
  final List<TaskItem> tasks;
  final List<ReminderItem> reminders;
  final int pendingMutationCount;
}

class OfflineSyncConflict {
  const OfflineSyncConflict({
    required this.mutation,
    required this.serverRow,
  });

  final OfflineMutation mutation;
  final Map<String, dynamic>? serverRow;
}

class TaskService {
  TaskService(this._client);

  final SupabaseClient _client;
  final OfflineDataStore _offlineStore = OfflineDataStore();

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

  Future<CachedUserData?> loadOfflineData() async {
    final snapshot = await _offlineStore.load(_userId);
    if (!snapshot.hasCachedData) return null;
    return CachedUserData(
      classes:
          snapshot.classes.map((row) => ScheduleClass.fromMap(row)).toList(),
      tasks: snapshot.tasks.map((row) => TaskItem.fromMap(row)).toList(),
      reminders:
          snapshot.reminders.map((row) => ReminderItem.fromMap(row)).toList(),
      pendingMutationCount: snapshot.pendingMutations.length,
    );
  }

  Future<int> pendingOfflineMutationCount() async =>
      (await _offlineStore.load(_userId)).pendingMutations.length;

  Future<bool> hasPendingOfflineMutation(String table, String id) async =>
      (await _offlineStore.load(_userId)).pendingMutations.any(
            (mutation) => mutation.table == table && mutation.id == id,
          );

  Future<void> cacheUserData({
    required List<ScheduleClass> classes,
    required List<TaskItem> tasks,
    required List<ReminderItem> reminders,
  }) async {
    final snapshot = await _offlineStore.load(_userId)
      ..cacheRemoteRows(
        'classes',
        classes.map((item) => item.toMap()).toList(),
      )
      ..cacheRemoteRows('tasks', tasks.map((item) => item.toMap()).toList())
      ..cacheRemoteRows(
        'reminders',
        reminders.map((item) => item.toMap()).toList(),
      );
    await _offlineStore.save(_userId, snapshot);
  }

  bool isNetworkError(Object error) {
    if (error is http.ClientException || error is TimeoutException) return true;
    final message = error.toString().toLowerCase();
    return message.contains('failed to fetch') ||
        message.contains('network is unreachable') ||
        message.contains('connection timed out') ||
        message.contains('socketexception') ||
        message.contains('network request failed');
  }

  Future<List<OfflineSyncConflict>> syncPendingChanges() async {
    final snapshot = await _offlineStore.load(_userId);
    final conflicts = <OfflineSyncConflict>[];
    for (final mutation
        in List<OfflineMutation>.from(snapshot.pendingMutations)) {
      final serverRow = await _loadRemoteRow(mutation.table, mutation.id);
      if (_sameRecord(mutation.table, mutation.local, serverRow)) {
        snapshot.finishMutation(mutation, serverRow);
        await _offlineStore.save(_userId, snapshot);
        continue;
      }
      if (!_sameRecord(mutation.table, mutation.base, serverRow)) {
        conflicts.add(OfflineSyncConflict(
          mutation: mutation,
          serverRow: serverRow,
        ));
        continue;
      }
      final savedRow = await _applyMutation(mutation);
      snapshot.finishMutation(mutation, savedRow);
      await _offlineStore.save(_userId, snapshot);
    }
    return conflicts;
  }

  Future<OfflineSyncConflict?> resolveOfflineConflict(
    OfflineSyncConflict conflict, {
    required bool keepLocal,
  }) async {
    final snapshot = await _offlineStore.load(_userId);
    final mutationIndex = snapshot.pendingMutations.indexWhere(
      (item) =>
          item.table == conflict.mutation.table &&
          item.id == conflict.mutation.id,
    );
    if (mutationIndex < 0) return null;
    final mutation = snapshot.pendingMutations[mutationIndex];
    final currentServerRow = await _loadRemoteRow(mutation.table, mutation.id);
    if (!_sameRecord(
      mutation.table,
      conflict.serverRow,
      currentServerRow,
    )) {
      return OfflineSyncConflict(
        mutation: mutation,
        serverRow: currentServerRow,
      );
    }
    if (keepLocal) {
      final acceptedMutation = OfflineMutation(
        table: mutation.table,
        id: mutation.id,
        base: currentServerRow,
        local: mutation.local,
      );
      final savedRow = await _applyMutation(acceptedMutation);
      snapshot.finishMutation(acceptedMutation, savedRow);
    } else {
      snapshot.finishMutation(mutation, currentServerRow);
    }
    await _offlineStore.save(_userId, snapshot);
    return null;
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
    final userId = _userId;
    final values = <String, dynamic>{
      'day': day,
      'subject': subject,
      'message': message,
      'color': color,
      'week_start': dateKey(weekStart),
      'is_exam': isExam,
    };
    if (scheduleId != null) values['schedule_id'] = scheduleId;
    final taskId = id ?? _newRecordId();
    final snapshot = await _offlineStore.load(userId);
    final previous = _findMutation(snapshot, 'tasks', taskId);
    final cachedTask = _findRow(snapshot, 'tasks', taskId);
    final base = previous != null
        ? previous.base
        : cachedTask ??
            (id == null ? null : await _loadRemoteRow('tasks', taskId));
    final local = <String, dynamic>{
      ...?cachedTask,
      ...?base,
      ...values,
      'id': taskId,
      'user_id': userId,
      'completed': cachedTask?['completed'] as bool? ??
          base?['completed'] as bool? ??
          false,
      'created_at': cachedTask?['created_at'] ??
          base?['created_at'] ??
          DateTime.now().toUtc().toIso8601String(),
    };
    await _submitMutation(
      snapshot,
      OfflineMutation(
        table: 'tasks',
        id: taskId,
        base: base,
        local: local,
      ),
    );
    return taskId;
  }

  Future<void> setTaskCompleted(String id, bool completed) async {
    await _updateCachedRow('tasks', id, {'completed': completed});
  }

  Future<void> deleteTask(String id) async {
    await _deleteCachedRow('tasks', id);
  }

  Future<void> saveReminder({
    String? id,
    required String subject,
    required String message,
    String? scheduleId,
  }) async {
    final userId = _userId;
    final values = <String, dynamic>{
      'subject': subject,
      'message': message,
    };
    if (scheduleId != null) values['schedule_id'] = scheduleId;
    final reminderId = id ?? _newRecordId();
    final snapshot = await _offlineStore.load(userId);
    final previous = _findMutation(snapshot, 'reminders', reminderId);
    final cachedReminder = _findRow(snapshot, 'reminders', reminderId);
    final base = previous != null
        ? previous.base
        : cachedReminder ??
            (id == null ? null : await _loadRemoteRow('reminders', reminderId));
    final local = <String, dynamic>{
      ...?cachedReminder,
      ...?base,
      ...values,
      'id': reminderId,
      'user_id': userId,
      'completed': cachedReminder?['completed'] as bool? ??
          base?['completed'] as bool? ??
          false,
      'created_at': cachedReminder?['created_at'] ??
          base?['created_at'] ??
          DateTime.now().toUtc().toIso8601String(),
    };
    await _submitMutation(
      snapshot,
      OfflineMutation(
        table: 'reminders',
        id: reminderId,
        base: base,
        local: local,
      ),
    );
  }

  Future<void> setReminderCompleted(String id, bool completed) async {
    await _updateCachedRow('reminders', id, {'completed': completed});
  }

  Future<void> deleteReminder(String id) async {
    await _deleteCachedRow('reminders', id);
  }

  Future<void> _submitMutation(
    OfflineDataSnapshot snapshot,
    OfflineMutation mutation,
  ) async {
    final before = OfflineDataSnapshot.fromMap(snapshot.toMap());
    snapshot.queueMutation(mutation);
    await _offlineStore.save(_userId, snapshot);
    Map<String, dynamic>? savedRow;
    try {
      savedRow = await _applyMutation(mutation);
    } catch (error) {
      if (isNetworkError(error)) return;
      await _offlineStore.save(_userId, before);
      rethrow;
    }
    snapshot.finishMutation(mutation, savedRow);
    await _offlineStore.save(_userId, snapshot);
  }

  Future<void> _updateCachedRow(
    String table,
    String id,
    Map<String, dynamic> updates,
  ) async {
    final userId = _userId;
    final snapshot = await _offlineStore.load(userId);
    final previous = _findMutation(snapshot, table, id);
    final cached = _findRow(snapshot, table, id);
    final base = previous?.base ?? cached ?? await _loadRemoteRow(table, id);
    if (base == null) {
      throw StateError('No se encontró el elemento que quieres actualizar.');
    }
    await _submitMutation(
      snapshot,
      OfflineMutation(
        table: table,
        id: id,
        base: previous == null ? base : previous.base,
        local: {...base, ...updates},
      ),
    );
  }

  Future<void> _deleteCachedRow(String table, String id) async {
    final userId = _userId;
    final snapshot = await _offlineStore.load(userId);
    final previous = _findMutation(snapshot, table, id);
    final cached = _findRow(snapshot, table, id);
    final base = previous?.base ?? cached ?? await _loadRemoteRow(table, id);
    if (base == null) {
      throw StateError('No se encontró el elemento que quieres eliminar.');
    }
    await _submitMutation(
      snapshot,
      OfflineMutation(
        table: table,
        id: id,
        base: previous == null ? base : previous.base,
        local: null,
      ),
    );
  }

  Future<Map<String, dynamic>?> _applyMutation(
    OfflineMutation mutation,
  ) async {
    if (mutation.local == null) {
      await _client
          .from(mutation.table)
          .delete()
          .eq('id', mutation.id)
          .eq('user_id', _userId);
      return null;
    }
    if (mutation.base == null) {
      final row = await _client
          .from(mutation.table)
          .insert(mutation.local!)
          .select()
          .single();
      return Map<String, dynamic>.from(row);
    }
    await _client
        .from(mutation.table)
        .update(mutation.local!)
        .eq('id', mutation.id)
        .eq('user_id', _userId);
    return Map<String, dynamic>.from(mutation.local!);
  }

  Future<Map<String, dynamic>?> _loadRemoteRow(String table, String id) async {
    final rows = await _client
        .from(table)
        .select()
        .eq('id', id)
        .eq('user_id', _userId)
        .limit(1);
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.single);
  }

  OfflineMutation? _findMutation(
    OfflineDataSnapshot snapshot,
    String table,
    String id,
  ) {
    for (final mutation in snapshot.pendingMutations) {
      if (mutation.table == table && mutation.id == id) return mutation;
    }
    return null;
  }

  Map<String, dynamic>? _findRow(
    OfflineDataSnapshot snapshot,
    String table,
    String id,
  ) {
    for (final row in snapshot.rowsFor(table)) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  bool _sameRecord(
    String table,
    Map<String, dynamic>? first,
    Map<String, dynamic>? second,
  ) {
    if (first == null || second == null) return first == second;
    final fields = switch (table) {
      'tasks' => const [
          'id',
          'day',
          'subject',
          'message',
          'color',
          'week_start',
          'is_exam',
          'completed',
          'schedule_id',
        ],
      'reminders' => const [
          'id',
          'subject',
          'message',
          'completed',
          'schedule_id',
        ],
      _ => throw ArgumentError.value(table, 'table', 'Unknown table'),
    };
    return fields.every((field) => first[field] == second[field]);
  }

  String _newRecordId() => _newSubjectId();
}
