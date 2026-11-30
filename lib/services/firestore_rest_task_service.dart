import '../data/schedule.dart';
import '../models/schedule_class.dart';
import '../models/task.dart';
import 'app_auth_service.dart';
import 'firestore_rest_client.dart';
import 'task_repository.dart';

class FirestoreRestTaskService implements TaskRepository {
  FirestoreRestTaskService({
    required String projectId,
    required AppAuthService auth,
    FirestoreRestClient? client,
  })  : _auth = auth,
        _firestore =
            client ?? FirestoreRestClient(projectId: projectId, auth: auth);

  final AppAuthService _auth;
  final FirestoreRestClient _firestore;

  String get _userId {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Inicia sesión para acceder a tus datos.');
    }
    return user.uid;
  }

  String get _memberName {
    final user = _auth.currentUser!;
    final displayName = user.displayName?.trim();
    if (displayName != null && displayName.isNotEmpty) return displayName;
    final emailName = user.email?.split('@').first;
    if (emailName != null && emailName.isNotEmpty) return emailName;
    return 'Usuario ${user.uid.substring(0, 6)}';
  }

  String _userCollection(String name) => 'users/$_userId/$name';
  String _sharedClass(String classId) => 'classes/$classId';

  @override
  Future<List<ScheduleClass>> loadClasses() async {
    final memberships = await _firestore.queryCollection(
      _userCollection('classes'),
      orderBy: 'created_at',
      descending: true,
    );
    final classes = await Future.wait(memberships.map((membership) async {
      final document =
          await _firestore.getDocument(_sharedClass(membership.id));
      if (document == null) {
        if (!membership.data.containsKey('name')) return null;
        return ScheduleClass.fromMap({
          ...membership.data,
          'id': membership.id,
        });
      }
      final classData = Map<String, dynamic>.from(document);
      for (final field in ['has_schedule', 'subjects', 'cells', 'times']) {
        if (membership.data.containsKey(field)) {
          classData[field] = membership.data[field];
        }
      }
      return ScheduleClass.fromMap({...classData, 'id': membership.id});
    }));
    return classes.whereType<ScheduleClass>().toList();
  }

  @override
  Future<String> createClass(String name, String accessCode,
      {ScheduleClass? scheduleTemplate}) async {
    final normalizedCode = _normalizeAccessCode(accessCode);
    if (!_validAccessCode(normalizedCode)) {
      throw ArgumentError(
          'El código debe tener entre 6 y 12 letras o números.');
    }
    final classId = _firestore.newDocumentId();
    final writes = [
      FirestoreRestWrite.set(
        _sharedClass(classId),
        {
          'name': name,
          'access_code': normalizedCode,
          'owner_id': _userId,
          'has_schedule': scheduleTemplate?.hasSchedule ?? false,
          'subjects': scheduleTemplate?.subjects
                  .map((subject) => subject.toMap())
                  .toList() ??
              <Map<String, dynamic>>[],
          'cells': scheduleTemplate?.cells ?? <String, String>{},
          'times': scheduleTemplate?.times ?? classTimes,
        },
        serverTimestampFields: const {'created_at'},
      ),
      FirestoreRestWrite.set(
        'class_codes/$normalizedCode',
        {'class_id': classId, 'created_by': _userId},
        mustNotExist: true,
        serverTimestampFields: const {'created_at'},
      ),
      FirestoreRestWrite.set(
        '${_userCollection('classes')}/$classId',
        {'access_code': normalizedCode},
        serverTimestampFields: const {'created_at'},
      ),
      FirestoreRestWrite.set(
        '${_sharedClass(classId)}/members/$_userId',
        {'display_name': _memberName},
        serverTimestampFields: const {'created_at'},
      ),
    ];
    try {
      await _firestore.commit(writes);
    } on FirestoreRestException catch (error) {
      if (error.statusCode == 409 || error.statusCode == 400) {
        final existingCode =
            await _firestore.getDocument('class_codes/$normalizedCode');
        if (existingCode != null) {
          throw StateError('Ese código ya está en uso. Elige otro.');
        }
      }
      rethrow;
    }
    return classId;
  }

  @override
  Future<String> joinClass(String accessCode) async {
    final normalizedCode = _normalizeAccessCode(accessCode);
    if (!_validAccessCode(normalizedCode)) {
      throw ArgumentError(
          'El código debe tener entre 6 y 12 letras o números.');
    }
    final code = await _firestore.getDocument('class_codes/$normalizedCode');
    final classId = code?['class_id'] as String?;
    if (classId == null) {
      throw StateError('No se ha encontrado ninguna clase con ese código.');
    }
    final membershipPath = '${_userCollection('classes')}/$classId';
    final membership = await _firestore.getDocument(membershipPath);
    if (membership == null) {
      await _firestore.commit([
        FirestoreRestWrite.set(
          membershipPath,
          {'access_code': normalizedCode},
          mustNotExist: true,
          serverTimestampFields: const {'created_at'},
        ),
      ]);
    }
    await _ensureClassMember(classId);
    return classId;
  }

  @override
  Future<void> renameClass(String classId, String name) async {
    final documentPath = await _classDocument(classId);
    await _firestore.commit([
      FirestoreRestWrite.set(documentPath, {'name': name}),
    ]);
  }

  @override
  Future<void> deleteClass(String classId) async {
    await _firestore.commit([
      FirestoreRestWrite.deletePath('${_userCollection('classes')}/$classId'),
      FirestoreRestWrite.deletePath(
          '${_sharedClass(classId)}/members/$_userId'),
    ]);
  }

  @override
  Future<List<ClassMember>> loadClassMembers(String classId) async {
    await _ensureClassMember(classId);
    final members = await _firestore.queryCollection(
      '${_sharedClass(classId)}/members',
      orderBy: 'display_name',
    );
    return members
        .map((document) => ClassMember(
              id: document.id,
              name: document.data['display_name'] as String? ??
                  'Usuario ${document.id.substring(0, 6)}',
            ))
        .toList();
  }

  Future<void> _ensureClassMember(String classId) async {
    final membership =
        await _firestore.getDocument('${_userCollection('classes')}/$classId');
    if (membership?['access_code'] is! String) return;
    final ownMemberPath = '${_sharedClass(classId)}/members/$_userId';
    if (await _firestore.getDocument(ownMemberPath) != null) return;
    await _firestore.commit([
      FirestoreRestWrite.set(
        ownMemberPath,
        {'display_name': _memberName},
        mustNotExist: true,
        serverTimestampFields: const {'created_at'},
      ),
    ]);
  }

  @override
  Future<List<TaskItem>> loadMemberTasks({
    required String classId,
    required String memberId,
  }) async {
    final documents = await _firestore.queryCollection(
      'users/$memberId/tasks',
      filterField: 'schedule_id',
      filterEquals: classId,
    );
    return documents
        .map((document) => TaskItem.fromMap({
              ...document.data,
              'id': document.id,
            }))
        .toList();
  }

  @override
  Future<List<ReminderItem>> loadMemberReminders({
    required String classId,
    required String memberId,
  }) async {
    final documents = await _firestore.queryCollection(
      'users/$memberId/reminders',
      filterField: 'schedule_id',
      filterEquals: classId,
    );
    return documents
        .map((document) => ReminderItem.fromMap({
              ...document.data,
              'id': document.id,
              'created_at': _createdAtDate(document.data['created_at']),
            }))
        .toList();
  }

  @override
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
    await _firestore.commit([
      FirestoreRestWrite.set(
        '${_userCollection('classes')}/$classId',
        {
          'has_schedule': hasSchedule,
          'subjects': subjects.map((subject) => subject.toMap()).toList(),
          'cells': cells,
          'times': times,
        },
      ),
    ]);
  }

  Future<String> _classDocument(String classId) async {
    final personalPath = '${_userCollection('classes')}/$classId';
    final membership = await _firestore.getDocument(personalPath);
    return membership?.containsKey('name') == true
        ? personalPath
        : _sharedClass(classId);
  }

  String _normalizeAccessCode(String value) => value.trim().toUpperCase();

  bool _validAccessCode(String value) =>
      RegExp(r'^[A-Z0-9]{6,12}$').hasMatch(value);

  @override
  Future<String> saveSubject({
    required String classId,
    required String name,
    required String teacher,
    required String color,
  }) async {
    final classItem = await _loadScheduleClass(classId);
    final subjectId = _firestore.newDocumentId();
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

  @override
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
    await _savePersonalSchedule(
      classId,
      hasSchedule: classItem.hasSchedule,
      subjects: classItem.subjects
          .map((subject) => subject.id == subjectId
              ? ClassSubject(
                  id: subject.id,
                  name: name,
                  teacher: teacher,
                  color: color,
                )
              : subject)
          .toList(),
      cells: classItem.cells,
      times: classItem.times,
    );
  }

  @override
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

  @override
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

  @override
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

  @override
  Future<List<TaskItem>> loadTasks() async {
    final documents = await _firestore.queryCollection(
      _userCollection('tasks'),
      orderBy: 'created_at',
      descending: true,
    );
    return documents
        .map((document) => TaskItem.fromMap({
              ...document.data,
              'id': document.id,
            }))
        .toList();
  }

  @override
  Future<List<ReminderItem>> loadReminders() async {
    final documents = await _firestore.queryCollection(
      _userCollection('reminders'),
      orderBy: 'created_at',
      descending: true,
    );
    return documents
        .map((document) => ReminderItem.fromMap({
              ...document.data,
              'id': document.id,
              'created_at': _createdAtDate(document.data['created_at']),
            }))
        .toList();
  }

  DateTime? _createdAtDate(Object? value) {
    if (value is DateTime) return value;
    return null;
  }

  @override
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
    final documentId = id ?? _firestore.newDocumentId();
    final values = <String, dynamic>{
      'day': day,
      'subject': subject,
      'message': message,
      'color': color,
      'week_start': dateKey(weekStart),
      'is_exam': isExam,
      if (scheduleId != null) 'schedule_id': scheduleId,
      if (id == null) 'completed': false,
    };
    await _firestore.commit([
      FirestoreRestWrite.set(
        '${_userCollection('tasks')}/$documentId',
        values,
        serverTimestampFields: id == null ? const {'created_at'} : const {},
      ),
    ]);
    return documentId;
  }

  @override
  Future<void> setTaskCompleted(String id, bool completed) async {
    await _firestore.commit([
      FirestoreRestWrite.set(
        '${_userCollection('tasks')}/$id',
        {'completed': completed},
      ),
    ]);
  }

  @override
  Future<void> deleteTask(String id) async {
    await _firestore.commit([
      FirestoreRestWrite.deletePath('${_userCollection('tasks')}/$id'),
    ]);
  }

  @override
  Future<void> saveReminder({
    String? id,
    required String subject,
    required String message,
    String? scheduleId,
  }) async {
    final documentId = id ?? _firestore.newDocumentId();
    await _firestore.commit([
      FirestoreRestWrite.set(
        '${_userCollection('reminders')}/$documentId',
        {
          'subject': subject,
          'message': message,
          if (scheduleId != null) 'schedule_id': scheduleId,
          if (id == null) 'completed': false,
        },
        serverTimestampFields: id == null ? const {'created_at'} : const {},
      ),
    ]);
  }

  @override
  Future<void> setReminderCompleted(String id, bool completed) async {
    await _firestore.commit([
      FirestoreRestWrite.set(
        '${_userCollection('reminders')}/$id',
        {'completed': completed},
      ),
    ]);
  }

  @override
  Future<void> deleteReminder(String id) async {
    await _firestore.commit([
      FirestoreRestWrite.deletePath('${_userCollection('reminders')}/$id'),
    ]);
  }
}
