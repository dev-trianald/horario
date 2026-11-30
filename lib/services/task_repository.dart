import '../models/schedule_class.dart';
import '../models/task.dart';

abstract interface class TaskRepository {
  Future<List<ScheduleClass>> loadClasses();

  Future<String> createClass(String name, String accessCode,
      {ScheduleClass? scheduleTemplate});

  Future<String> joinClass(String accessCode);

  Future<void> renameClass(String classId, String name);

  Future<void> deleteClass(String classId);

  Future<List<ClassMember>> loadClassMembers(String classId);

  Future<List<TaskItem>> loadMemberTasks({
    required String classId,
    required String memberId,
  });

  Future<List<ReminderItem>> loadMemberReminders({
    required String classId,
    required String memberId,
  });

  Future<void> createSchedule(String classId);

  Future<String> saveSubject({
    required String classId,
    required String name,
    required String teacher,
    required String color,
  });

  Future<void> updateSubject({
    required String classId,
    required String subjectId,
    required String name,
    required String teacher,
    required String color,
  });

  Future<void> setScheduleCell({
    required String classId,
    required String day,
    required int period,
    required String? subjectId,
  });

  Future<void> moveScheduleCell({
    required String classId,
    required String fromDay,
    required int fromPeriod,
    required String toDay,
    required int toPeriod,
    required String subjectId,
    required String? destinationSubjectId,
  });

  Future<void> updateScheduleTimes({
    required String classId,
    required List<String> times,
  });

  Future<List<TaskItem>> loadTasks();

  Future<List<ReminderItem>> loadReminders();

  Future<String> saveTask({
    String? id,
    required String day,
    required String subject,
    required String message,
    required String color,
    required DateTime weekStart,
    required bool isExam,
    String? scheduleId,
  });

  Future<void> setTaskCompleted(String id, bool completed);

  Future<void> deleteTask(String id);

  Future<void> saveReminder({
    String? id,
    required String subject,
    required String message,
    String? scheduleId,
  });

  Future<void> setReminderCompleted(String id, bool completed);

  Future<void> deleteReminder(String id);
}
