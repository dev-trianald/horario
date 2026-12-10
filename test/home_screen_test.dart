import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskdam/data/schedule.dart';
import 'package:taskdam/models/schedule_class.dart';
import 'package:taskdam/models/task.dart';
import 'package:taskdam/services/app_update_service.dart';
import 'package:taskdam/services/task_service.dart';
import 'package:taskdam/screens/home_screen.dart';

import 'support/memory_supabase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const packageInfoChannel =
      MethodChannel('dev.fluttercommunity.plus/package_info');
  const widgetChannel = MethodChannel('taskdam/android_widget');
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(widgetChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            packageInfoChannel,
            (_) async => {
                  'appName': 'TaskDAM',
                  'packageName': 'com.example.taskdam',
                  'version': '1.0.2',
                  'buildNumber': '3',
                  'buildSignature': '',
                });
  });

  testWidgets('signed-out class home opens social sign-in options',
      (tester) async {
    final client = await MemorySupabase().clientFor();
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.textContaining('Google o correo'), findsOneWidget);
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();

    expect(find.text('Continuar con Google'), findsOneWidget);
    expect(find.text('o con correo electrónico'), findsOneWidget);
  });

  testWidgets('shows the update popup on launch and from settings',
      (tester) async {
    final service = AppUpdateService(
      installedBuildNumber: () async => 100001,
      client: MockClient((_) async => http.Response(
            jsonEncode({
              'tag_name': 'taskdam-build-100002',
              'name': 'TaskDAM Android 100002',
              'assets': [
                {
                  'name': 'app-release.apk',
                  'browser_download_url':
                      'https://github.com/dev-trianald/horario/releases/download/taskdam-build-100002/app-release.apk',
                },
              ],
            }),
            200,
          )),
    );
    addTearDown(service.dispose);
    final client = await MemorySupabase().clientFor();

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client, appUpdateService: service),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Actualización nueva'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Actualizar'), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Actualización nueva'), findsNothing);

    await tester.tap(find.byTooltip('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('Versión 1.0.2+3'), findsOneWidget);
    await tester.tap(find.text('Buscar actualizaciones'));
    await tester.pump();
    expect(find.text('Actualización nueva'), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manual update check confirms when the app is up to date',
      (tester) async {
    final service = AppUpdateService(
      installedBuildNumber: () async => 100002,
      client: MockClient((_) async => http.Response('', 404)),
    );
    addTearDown(service.dispose);
    final client = await MemorySupabase().clientFor();

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client, appUpdateService: service),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ajustes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buscar actualizaciones'));
    await tester.pumpAndSettle();

    expect(find.text('Ya tienes la versión más reciente.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('opens detailed productivity statistics from the compact card',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final client = await MemorySupabase().clientFor(
      uid: 'dashboard-student',
      email: 'student@example.com',
    );
    final service = TaskService(client);
    final today = DateTime.now();
    await service.saveTask(
      day: calendarWeekdays[today.weekday - 1],
      subject: 'Matemáticas',
      message: 'Preparar examen',
      color: '#2787A0',
      weekStart: mondayOf(today),
      isExam: true,
    );
    await service.saveTask(
      day: calendarWeekdays[today.weekday - 1],
      subject: 'Historia',
      message: 'Preparar la semana siguiente',
      color: '#2787A0',
      weekStart: mondayOf(today.add(const Duration(days: 7))),
      isExam: false,
    );

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Tu productividad'), findsOneWidget);
    final productivityIcon =
        find.byKey(const ValueKey('productivity-dashboard-icon'));
    expect(productivityIcon, findsOneWidget);
    expect(
      find.descendant(of: productivityIcon, matching: find.byType(Container)),
      findsNWidgets(3),
    );
    expect(
      find.text('2 pendientes · 1 próximos 7 días'),
      findsOneWidget,
    );
    await tester.tap(find.text('Tu productividad'));
    await tester.pumpAndSettle();

    expect(find.text('Estadísticas'), findsOneWidget);
    expect(find.text('Tu progreso'), findsOneWidget);
    expect(find.text('Progreso total'), findsOneWidget);
    expect(find.text('Estado de las tareas'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Tareas por día · próximos 7 días'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Tareas por día · próximos 7 días'), findsOneWidget);
    await tester.tap(find.byTooltip('Volver al inicio'));
    await tester.pumpAndSettle();
    expect(find.text('Tu productividad'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('desktop statistics fit without scrolling and center 88 percent',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1230, 768);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final client = await MemorySupabase().clientFor(
      uid: 'desktop-statistics-student',
      email: 'statistics@example.com',
    );
    final service = TaskService(client);
    final today = DateTime.now();
    for (var index = 0; index < 8; index++) {
      final taskId = await service.saveTask(
        day: calendarWeekdays[today.weekday - 1],
        subject: 'Asignatura $index',
        message: 'Tarea $index',
        color: '#2787A0',
        weekStart: mondayOf(today),
        isExam: false,
      );
      if (index < 7) await service.setTaskCompleted(taskId, true);
    }

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('productivity-dashboard-icon')),
        findsOneWidget);
    await tester.tap(find.text('Tu productividad'));
    await tester.pumpAndSettle();

    expect(find.text('88%'), findsOneWidget);
    expect(find.text('Tareas por día · próximos 7 días'), findsOneWidget);
    expect(find.byType(ListView), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows cached data and accepts task edits offline',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'offline-home-student',
      email: 'offline@example.com',
    );
    final service = TaskService(client);
    final classId = await service.createClass(
      '2º DAM',
      'OFFLINE2',
      scheduleTemplate: const ScheduleClass(
        id: 'offline-template',
        name: 'Horario',
        hasSchedule: true,
        subjects: [
          ClassSubject(
            id: 'programacion',
            name: 'Programación',
            teacher: 'Lucía',
            color: '#2787A0',
          ),
        ],
        cells: {'Lunes_0': 'programacion'},
      ),
    );
    await service.saveTask(
      day: 'Lunes',
      subject: 'Programación',
      message: 'Tarea guardada',
      color: '#2787A0',
      weekStart: mondayOf(DateTime.now()),
      isExam: false,
      scheduleId: classId,
    );
    await service.cacheUserData(
      classes: await service.loadClasses(),
      tasks: await service.loadTasks(),
      reminders: await service.loadReminders(),
    );
    backend.isOffline = true;

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Sin conexión · cambios locales'), findsOneWidget);
    await tester.tap(find.text('2º DAM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tareas').last);
    await tester.pumpAndSettle();
    expect(find.text('Tarea guardada'), findsOneWidget);

    await tester.tap(find.byTooltip('Marcar como completada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Reabrir tarea'), findsOneWidget);
    expect(find.text('Sin conexión · cambios locales'), findsOneWidget);
  });

  testWidgets('asks which version to keep when offline changes conflict',
      (tester) async {
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'offline-conflict-student',
      email: 'offline@example.com',
    );
    final service = TaskService(client);
    final taskId = await service.saveTask(
      day: 'Lunes',
      subject: 'IP2',
      message: 'Versión inicial',
      color: '#2787A0',
      weekStart: mondayOf(DateTime.now()),
      isExam: false,
    );
    backend.isOffline = true;
    await service.saveTask(
      id: taskId,
      day: 'Lunes',
      subject: 'IP2',
      message: 'Cambio local',
      color: '#2787A0',
      weekStart: mondayOf(DateTime.now()),
      isExam: false,
    );
    backend.isOffline = false;
    backend.update(
      'tasks',
      id: taskId,
      values: {'message': 'Cambio en servidor'},
    );

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Cambios sin conexión en conflicto'), findsOneWidget);
    expect(find.text('Usar versión del servidor'), findsOneWidget);
    expect(find.text('Mantener mis cambios'), findsOneWidget);
    await tester.tap(find.text('Usar versión del servidor'));
    await tester.pumpAndSettle();
    expect(find.text('Cambios sin conexión en conflicto'), findsNothing);
    expect(
        find.textContaining('cambios pendientes de sincronizar'), findsNothing);
  });

  testWidgets('shows the saved timetable read-only after signing out',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'offline-student',
      email: 'student@example.com',
    );
    final service = TaskService(client);
    await service.createClass(
      '2º DAM',
      'OFFLINE1',
      scheduleTemplate: const ScheduleClass(
        id: 'offline-template',
        name: 'Horario',
        hasSchedule: true,
        subjects: [
          ClassSubject(
            id: 'programacion',
            name: 'Programación',
            teacher: 'Lucía',
            color: '#2787A0',
          ),
        ],
        cells: {'Lunes_0': 'programacion'},
      ),
    );
    expect(
      (await service.loadClasses()).single.subjects.single.name,
      'Programación',
    );
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2º DAM').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lunes').first);
    await tester.pumpAndSettle();
    await client.auth.signOut();
    await tester.pumpAndSettle();

    expect(find.text('Horario guardado · Solo lectura'), findsOneWidget);
    expect(find.text('Programación'), findsOneWidget);
    expect(find.text('Lucía'), findsOneWidget);
    expect(find.text('Editar horario'), findsNothing);
    expect(find.text('Crear asignatura'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        key: const ValueKey('offline-restart'),
        client: await backend.clientFor(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Horario guardado · Solo lectura'), findsOneWidget);
    await tester.tap(find.text('Lunes').first);
    await tester.pumpAndSettle();
    expect(find.text('Programación'), findsOneWidget);
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    expect(find.text('Lunes'), findsOneWidget);
    expect(find.text('Lucía'), findsOneWidget);
    expect(find.text('Editar horario'), findsNothing);

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        key: const ValueKey('different-account'),
        client: await backend.clientFor(uid: 'different-student'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Horario guardado · Solo lectura'), findsNothing);
    expect(find.text('Programación'), findsNothing);
  });

  testWidgets('desktop creates a class and keeps the weekly dashboard',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(await _app());
    await tester.pumpAndSettle();

    expect(find.text('Mis clases'), findsNWidgets(3));
    await _createClassAndSchedule(tester);

    expect(find.text('Tu productividad'), findsOneWidget);
    expect(find.text('Por recordar'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Crear asignatura'), findsOneWidget);
    expect(find.text('Editar horario'), findsOneWidget);
    for (final day in ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes']) {
      expect(find.text(day), findsOneWidget);
    }
    expect(find.text('RECREO'), findsOneWidget);
  });

  testWidgets('joins a class from the search flow using its access code',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final backend = MemorySupabase();
    final creatorClient = await backend.clientFor(
      uid: 'creator',
      email: 'creator@example.com',
    );
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        key: const ValueKey('student-account'),
        client: creatorClient,
      ),
    ));
    await tester.pumpAndSettle();
    await _createClassAndSchedule(tester);

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        client: await backend.clientFor(
          uid: 'student',
          email: 'student@example.com',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buscar una clase'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'dam2026');
    await tester.tap(find.widgetWithText(FilledButton, 'Buscar clase'));
    await tester.pumpAndSettle();

    expect(find.text('2º DAM'), findsWidgets);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets(
      'class users can add a member tasks and reminders to their schedule',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 760);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final backend = MemorySupabase();
    final ownerClient = await backend.clientFor(
      uid: 'class-owner',
      email: 'owner@example.com',
    );
    final owner = TaskService(ownerClient);
    final classId = await owner.createClass('2º DAM', 'DAM2026');
    final sharedExamTaskId = await owner.saveTask(
      day: 'Lunes',
      subject: 'Programación',
      message: 'Apunte para compartir',
      color: '#2787A0',
      weekStart: DateTime(2026, 9, 28),
      isExam: true,
      scheduleId: classId,
    );
    final completedTaskId = await owner.saveTask(
      day: 'Martes',
      subject: 'Programación',
      message: 'Tarea completada compartida',
      color: '#2787A0',
      weekStart: DateTime(2026, 9, 28),
      isExam: false,
      scheduleId: classId,
    );
    await owner.setTaskCompleted(completedTaskId, true);
    await owner.saveReminder(
      subject: 'Programación',
      message: 'Recordatorio completado compartido',
      scheduleId: classId,
    );
    final completedReminder = (await owner.loadReminders()).single;
    await owner.setReminderCompleted(completedReminder.id, true);
    await owner.saveReminder(
      subject: 'Programación',
      message: 'Recordatorio pendiente compartido',
      scheduleId: classId,
    );
    final viewerClient = await backend.clientFor(
      uid: 'class-viewer',
      email: 'viewer@example.com',
    );
    await TaskService(viewerClient).joinClass('DAM2026');

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: viewerClient),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2º DAM').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usuarios'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('owner'));
    await tester.pumpAndSettle();

    expect(find.text('Calendario compartido'), findsOneWidget);
    final today = DateTime.now();
    final monthDifference =
        (DateTime(2026, 9).year - today.year) * 12 + 9 - today.month;
    final monthNavigation = monthDifference < 0
        ? find.byTooltip('Mes anterior del usuario')
        : find.byTooltip('Mes siguiente del usuario');
    for (var month = 0; month < monthDifference.abs(); month++) {
      await tester.tap(monthNavigation);
      await tester.pumpAndSettle();
    }
    final selectedDayHeader =
        find.byKey(const ValueKey('member-calendar-selected-day-header'));
    final selectedDayHeaderTopBeforeTap =
        tester.getTopLeft(selectedDayHeader).dy;
    await tester.tap(find
        .byKey(const ValueKey('member-calendar-date-class-owner-2026-09-28')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(selectedDayHeader).dy,
      lessThan(selectedDayHeaderTopBeforeTap),
    );
    expect(
      tester.getRect(selectedDayHeader).bottom,
      lessThanOrEqualTo(
          tester.view.physicalSize.height / tester.view.devicePixelRatio),
    );
    tester.view.physicalSize = const Size(390, 1800);
    await tester.pumpAndSettle();
    expect(find.text('Lunes · 28/09/2026'), findsOneWidget);
    expect(
        find.textContaining('Examen · Apunte para compartir'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('member-calendar-app-icon')), findsOneWidget);
    expect(find.byIcon(Icons.school_outlined), findsWidgets);
    expect(find.byIcon(Icons.checklist_rounded), findsNothing);
    expect(find.text('Tareas y exámenes'), findsNothing);
    expect(find.text('Completadas'), findsNothing);
    expect(find.text('Lunes · Apunte para compartir'), findsNothing);
    expect(find.text('Recordatorios'), findsNWidgets(2));

    final examTask =
        find.byKey(ValueKey('member-calendar-task-$sharedExamTaskId'));
    final addExamButton = find.descendant(
      of: examTask,
      matching: find.text('Agregar a tu horario'),
    );
    expect(addExamButton, findsOneWidget);
    await tester.ensureVisible(addExamButton);
    await tester.tap(addExamButton);
    await tester.pumpAndSettle();
    final viewerTasks =
        backend.rows('tasks', where: {'user_id': 'class-viewer'});
    expect(viewerTasks, hasLength(1));
    expect(viewerTasks.single, containsPair('is_exam', true));
    expect(viewerTasks.single, containsPair('schedule_id', classId));

    await tester.tap(find
        .byKey(const ValueKey('member-calendar-date-class-owner-2026-09-29')));
    await tester.pumpAndSettle();
    expect(find.text('Martes · 29/09/2026'), findsOneWidget);
    expect(find.text('Tarea · Tarea completada compartida'), findsOneWidget);
    final selectedMemberTask =
        find.byKey(ValueKey('member-calendar-task-$completedTaskId'));
    expect(
      find.descendant(
        of: selectedMemberTask,
        matching: find.byIcon(Icons.checklist),
      ),
      findsOneWidget,
    );

    expect(find.text('Recordatorio pendiente compartido'), findsOneWidget);
    expect(find.text('Recordatorio completado compartido'), findsOneWidget);
    expect(find.text('Completados'), findsOneWidget);
    final reminderCard = find.ancestor(
      of: find.text('Recordatorio pendiente compartido'),
      matching: find.byType(Card),
    );
    expect(
      find.descendant(of: reminderCard, matching: find.byType(IconButton)),
      findsNothing,
    );
    expect(find.text('Agregar a tu horario'), findsNWidgets(3));

    final lastAddButton = find.text('Agregar a tu horario').last;
    await tester.ensureVisible(lastAddButton);
    await tester.tap(lastAddButton);
    await tester.pumpAndSettle();
    final viewerReminders =
        backend.rows('reminders', where: {'user_id': 'class-viewer'});
    expect(viewerReminders, hasLength(1));
    expect(viewerReminders.single, containsPair('schedule_id', classId));
    expect(find.text('Agregado a tu horario'), findsOneWidget);
  });

  testWidgets('desktop adds a subject to an empty timetable cell',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(await _app());
    await tester.pumpAndSettle();
    await _createClassAndSchedule(tester);

    await tester.tap(find.text('Crear asignatura'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Programación');
    await tester.enterText(find.byType(TextFormField).at(1), 'Lucía');
    await tester.tap(find.widgetWithText(FilledButton, 'Añadir asignatura'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('schedule-cell-Lunes-0')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('schedule-cell-Lunes-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Programación').last);
    await tester.pumpAndSettle();

    expect(find.text('Programación'), findsOneWidget);
    expect(find.text('Lucía'), findsOneWidget);
  });

  testWidgets('edits subject details and timetable hours', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'schedule-editor',
      email: 'editor@example.com',
    );
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client),
    ));
    await tester.pumpAndSettle();
    await _createClassAndSchedule(tester);

    await tester.tap(find.text('Crear asignatura'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Programación');
    await tester.enterText(find.byType(TextFormField).at(1), 'Lucía');
    await tester.tap(find.widgetWithText(FilledButton, 'Añadir asignatura'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('schedule-cell-Lunes-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Programación').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Editar horas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '08:30');
    await tester.enterText(find.byType(TextFormField).at(1), '09:30');
    tester
        .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Guardar horas'))
        .onPressed!
        .call();
    await tester.pumpAndSettle();
    var schedule = backend.rows('class_members').single['schedule']
        as Map<String, dynamic>;
    expect(schedule['times'].first, '08:30 - 09:30');

    await tester.tap(find.text('Editar asignaturas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Programación').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Desarrollo');
    await tester.enterText(find.byType(TextFormField).at(1), 'María');
    await tester.tap(find.byKey(const ValueKey('subject-color-ff59666a')));
    await tester.pumpAndSettle();
    final saveSubjectButton =
        find.widgetWithText(FilledButton, 'Guardar cambios');
    tester.widget<FilledButton>(saveSubjectButton).onPressed!.call();
    await tester.pumpAndSettle();
    schedule = backend.rows('class_members').single['schedule']
        as Map<String, dynamic>;
    var savedSubject = schedule['subjects'].first as Map;
    expect(savedSubject['name'], 'Desarrollo');
    expect(savedSubject['teacher'], 'María');
    expect(savedSubject['color'], '#59666a');
    expect(find.text('Editar horas'), findsOneWidget);
  });

  test('schedule edits are private to each class member', () async {
    final backend = MemorySupabase();
    final ownerService = TaskService(await backend.clientFor(
      uid: 'schedule-owner',
      email: 'owner@example.com',
    ));
    const initialSchedule = ScheduleClass(
      id: 'template',
      name: 'Horario inicial',
      hasSchedule: true,
      subjects: [
        ClassSubject(
          id: 'math',
          name: 'Matemáticas',
          teacher: 'Ana',
          color: '#2787A0',
        ),
      ],
      cells: {'Lunes_0': 'math'},
    );
    final classId = await ownerService.createClass(
      '2º DAM',
      'DAM2026',
      scheduleTemplate: initialSchedule,
    );

    await ownerService.setScheduleCell(
      classId: classId,
      day: 'Lunes',
      period: 0,
      subjectId: null,
    );
    expect((await ownerService.loadClasses()).single.cells, isEmpty);

    final viewerService = TaskService(await backend.clientFor(
      uid: 'schedule-viewer',
      email: 'viewer@example.com',
    ));
    await viewerService.joinClass('DAM2026');
    expect(
      (await viewerService.loadClasses()).single.cells['Lunes_0'],
      'math',
    );

    await viewerService.setScheduleCell(
      classId: classId,
      day: 'Lunes',
      period: 0,
      subjectId: null,
    );
    await viewerService.saveSubject(
      classId: classId,
      name: 'Programación',
      teacher: 'Lucía',
      color: '#D35400',
    );
    await viewerService.updateSubject(
      classId: classId,
      subjectId: 'math',
      name: 'Álgebra',
      teacher: 'Elena',
      color: '#2D8A62',
    );
    await viewerService.updateScheduleTimes(
      classId: classId,
      times: ['08:30 - 09:30', ...classTimes.skip(1)],
    );

    expect((await viewerService.loadClasses()).single.cells, isEmpty);
    expect(
      (await viewerService.loadClasses()).single.subjects,
      hasLength(2),
    );
    expect((await viewerService.loadClasses()).single.subjects.first.name,
        'Álgebra');
    expect((await viewerService.loadClasses()).single.times.first,
        '08:30 - 09:30');
    expect((await ownerService.loadClasses()).single.cells, isEmpty);
    expect(
      (await ownerService.loadClasses()).single.subjects,
      hasLength(1),
    );
    expect((await ownerService.loadClasses()).single.subjects.first.name,
        'Matemáticas');
    expect((await ownerService.loadClasses()).single.times.first,
        classTimes.first);
    final sharedClass = backend.row('classes', id: classId);
    expect(sharedClass?['cells'], {'Lunes_0': 'math'});
    expect(sharedClass?['subjects'], hasLength(1));
    expect(sharedClass?['times'], classTimes);
  });

  testWidgets('renames the selected class from its title action',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(await _app());
    await tester.pumpAndSettle();
    await _createClassAndSchedule(tester);

    await tester.tap(find.byTooltip('Editar nombre de la clase'));
    await tester.pumpAndSettle();
    expect(find.text('2º DAM'), findsWidgets);
    await tester.enterText(find.byType(TextFormField).first, '2º DAM tarde');
    await tester.tap(find.text('Guardar nombre'));
    await tester.pumpAndSettle();

    expect(find.text('2º DAM tarde'), findsWidgets);
  });

  testWidgets('opens the standalone calendar from the class app bar',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(await _app());
    await tester.pumpAndSettle();
    await _createClassAndSchedule(tester);

    await tester.tap(find.byTooltip('Abrir calendario'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('calendar-month-grid')), findsOneWidget);
    expect(find.text('Calendario'), findsOneWidget);
    expect(find.byTooltip('Volver a la clase'), findsOneWidget);
    expect(find.byTooltip('Editar nombre de la clase'), findsNothing);

    await tester.tap(find.byTooltip('Volver a la clase'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('calendar-month-grid')), findsNothing);
    expect(find.text('Pendientes'), findsWidgets);
    expect(find.byTooltip('Abrir calendario'), findsOneWidget);
  });

  testWidgets('opens the calendar from mobile class navigation',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(await _app());
    await tester.pumpAndSettle();
    await _createClassAndSchedule(tester);

    await tester.tap(find.text('Calendario').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('calendar-month-grid')), findsOneWidget);
    expect(find.text('Calendario'), findsNWidgets(2));

    await tester.tap(find.text('Horario').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('calendar-month-grid')), findsNothing);
    expect(find.text('Horario'), findsWidgets);
  });

  testWidgets('creates a class from an existing schedule', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(await _app());
    await tester.pumpAndSettle();
    await _createClassAndSchedule(tester);

    await tester.tap(find.byTooltip('Volver a mis clases'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear clase').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '2º DAM tarde');
    await tester.enterText(find.byType(TextFormField).at(1), 'TARDE26');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2º DAM').last);
    final saveButton = find.widgetWithText(FilledButton, 'Crear clase').last;
    tester.widget<FilledButton>(saveButton).onPressed!.call();
    await tester.pumpAndSettle();

    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('2º DAM tarde'), findsWidgets);
    expect(find.text('Aún no hay horario'), findsNothing);
  });

  testWidgets('deletes a class after confirmation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(await _app());
    await tester.pumpAndSettle();
    await _createClassAndSchedule(tester);

    await tester.tap(find.byTooltip('Volver a mis clases'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Salir de la clase'));
    await tester.pumpAndSettle();

    expect(find.text('¿Salir de "2º DAM"?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Salir'));
    await tester.pumpAndSettle();

    expect(find.text('Aún no has creado ninguna clase.'), findsOneWidget);
  });

  testWidgets('mobile keeps day selection and bottom navigation',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await tester.pumpWidget(await _app());
    await tester.pumpAndSettle();
    await _createClassAndSchedule(tester);

    expect(find.byType(ChoiceChip), findsNWidgets(5));
    expect(find.byType(NavigationBar), findsOneWidget);
    final reminderLabel = tester.widget<Text>(find.text('Recordatorios'));
    expect(reminderLabel.style?.fontSize, 9);
    expect(reminderLabel.style?.letterSpacing, -0.5);
    await tester.tap(find.text('Lunes'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('schedule-cell-Lunes-0')), findsOneWidget);
    expect(find.text('Crear asignatura'), findsOneWidget);
  });

  testWidgets('calendar is a separate month view and saves weekend tasks',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final backend = MemorySupabase();
    final client = await backend.clientFor(
      uid: 'calendar-student',
      email: 'student@example.com',
    );
    final service = TaskService(client);
    final classId = await service.createClass(
      '2º DAM',
      'CAL2026',
      scheduleTemplate: const ScheduleClass(
        id: 'calendar-template',
        name: 'Horario',
        hasSchedule: true,
        subjects: [
          ClassSubject(
            id: 'programacion',
            name: 'Programación',
            teacher: 'Lucía',
            color: '#2787A0',
          ),
        ],
        cells: {},
      ),
    );
    final now = DateTime.now();
    final taskDate = DateTime(now.year, now.month, 10);
    final weekStart = mondayOf(taskDate);
    final taskDay = calendarWeekdays[taskDate.weekday - 1];
    final initialTaskId = await service.saveTask(
      day: taskDay,
      subject: 'Programación',
      message: 'Entregar práctica',
      color: '#2787A0',
      weekStart: weekStart,
      isExam: false,
      scheduleId: classId,
    );
    for (final message in ['Repasar ejercicios', 'Preparar exposición']) {
      await service.saveTask(
        day: taskDay,
        subject: 'Programación',
        message: message,
        color: '#2787A0',
        weekStart: weekStart,
        isExam: false,
        scheduleId: classId,
      );
    }

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(client: client),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Calendario'));
    await tester.pumpAndSettle();

    expect(find.text('LUN'), findsOneWidget);
    expect(find.text('MAR'), findsOneWidget);
    expect(find.text('MIÉ'), findsOneWidget);
    expect(find.text('JUE'), findsOneWidget);
    expect(find.text('VIE'), findsOneWidget);
    expect(find.text('SÁB'), findsOneWidget);
    expect(find.text('DOM'), findsOneWidget);
    final monthGrid = find.byKey(const ValueKey('calendar-month-grid'));
    expect(tester.getSize(monthGrid).width, lessThanOrEqualTo(390));
    final taskCell = find.byKey(ValueKey('calendar-date-${dateKey(taskDate)}'));
    await tester.ensureVisible(taskCell);
    final moreTasks =
        find.byKey(ValueKey('calendar-more-${dateKey(taskDate)}'));
    expect(moreTasks, findsOneWidget);
    expect(find.descendant(of: moreTasks, matching: find.text('+2 más')),
        findsOneWidget);
    await tester.tap(moreTasks);
    await tester.pumpAndSettle();
    expect(find.text('Entregar práctica'), findsOneWidget);
    expect(find.text('Repasar ejercicios'), findsOneWidget);
    expect(find.text('Preparar exposición'), findsOneWidget);
    final toggleTaskButton = find.byKey(
      ValueKey('calendar-day-task-toggle-$initialTaskId'),
    );
    expect(toggleTaskButton, findsOneWidget);
    final pendingStatusMark = find.byKey(
      ValueKey('calendar-day-task-status-$initialTaskId-pending'),
    );
    final completedStatusMark = find.byKey(
      ValueKey('calendar-day-task-status-$initialTaskId-completed'),
    );
    expect(pendingStatusMark, findsOneWidget);
    await tester.tap(toggleTaskButton);
    await tester.pumpAndSettle();
    expect(backend.row('tasks', id: initialTaskId)?['completed'], isTrue);
    expect(pendingStatusMark, findsNothing);
    expect(completedStatusMark, findsOneWidget);
    expect(
      tester.widget<IconButton>(toggleTaskButton).tooltip,
      'Marcar como pendiente',
    );
    await tester.tap(toggleTaskButton);
    await tester.pumpAndSettle();
    expect(backend.row('tasks', id: initialTaskId)?['completed'], isFalse);
    expect(completedStatusMark, findsNothing);
    expect(pendingStatusMark, findsOneWidget);
    expect(
      tester.widget<IconButton>(toggleTaskButton).tooltip,
      'Marcar como completada',
    );
    await tester.tap(find.text('Entregar práctica').first);
    await tester.pumpAndSettle();
    expect(find.text('Editar apunte'), findsOneWidget);
    await tester.enterText(
        find.byType(TextFormField).first, 'Entregar práctica actualizada');
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    final updatedTask = backend.row('tasks', id: initialTaskId);
    expect(updatedTask?['message'], 'Entregar práctica actualizada');

    await tester.tapAt(tester.getTopLeft(taskCell) + const Offset(14, 15));
    await tester.pumpAndSettle();
    expect(find.text('Entregar práctica actualizada'), findsOneWidget);
    expect(find.text('Repasar ejercicios'), findsOneWidget);
    expect(find.text('Preparar exposición'), findsOneWidget);
    Navigator.of(
      tester.element(find.text('Entregar práctica actualizada')),
    ).pop();
    await tester.pumpAndSettle();

    final sourceTask = find.descendant(
      of: taskCell,
      matching: find.byWidgetPredicate(
        (widget) => widget is Draggable<TaskItem>,
      ),
    );
    final draggedTask =
        tester.widget<Draggable<TaskItem>>(sourceTask.first).data!;
    final draggedTaskId = draggedTask.id;
    final targetDate = taskDate.add(const Duration(days: 1));
    final targetCell =
        find.byKey(ValueKey('calendar-drop-date-${dateKey(targetDate)}'));
    await tester.ensureVisible(sourceTask);
    final drag = await tester.startGesture(
      tester.getCenter(sourceTask),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveTo(tester.getCenter(targetCell),
        timeStamp: const Duration(milliseconds: 500));
    await drag.up();
    await tester.pumpAndSettle();

    final movedDocument = backend.row('tasks', id: draggedTaskId);
    expect(movedDocument?['day'], calendarWeekdays[targetDate.weekday - 1]);
    expect(movedDocument?['week_start'], dateKey(mondayOf(targetDate)));
    expect(
        find.byKey(ValueKey('calendar-drag-$draggedTaskId')), findsOneWidget);
    expect(
        find.text(
            'Tarea movida al ${calendarWeekdays[targetDate.weekday - 1]}. Conecta Google Calendar desde Ajustes para sincronizarla.'),
        findsOneWidget);

    var saturdayDate = DateTime(now.year, now.month, 1);
    while (saturdayDate.weekday != DateTime.saturday) {
      saturdayDate = saturdayDate.add(const Duration(days: 1));
    }
    final saturdayCell =
        find.byKey(ValueKey('calendar-date-${dateKey(saturdayDate)}'));
    await tester.ensureVisible(saturdayCell);
    await tester.tapAt(tester.getTopLeft(saturdayCell) + const Offset(14, 15));
    await tester.pumpAndSettle();
    expect(find.text('No hay tareas para este día.'), findsOneWidget);
    Navigator.of(tester.element(find.text('No hay tareas para este día.')))
        .pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Añadir tarea'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
              find.byType(DropdownButtonFormField<String>).at(1))
          .initialValue,
      'Sábado',
    );
    await tester.enterText(find.byType(TextFormField).first, 'Repasar apuntes');
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();

    final savedTasks =
        backend.rows('tasks', where: {'user_id': 'calendar-student'});
    expect(savedTasks, hasLength(4));
    expect(
      savedTasks.any((task) =>
          task['day'] == 'Sábado' &&
          task['week_start'] == dateKey(mondayOf(saturdayDate))),
      isTrue,
    );
    expect(
      find.descendant(
          of: saturdayCell,
          matching: find.text('Programación: Repasar apuntes')),
      findsOneWidget,
    );

    final createdTask =
        savedTasks.singleWhere((task) => task['message'] == 'Repasar apuntes');
    await tester.tapAt(tester.getTopLeft(saturdayCell) + const Offset(14, 15));
    await tester.pumpAndSettle();
    expect(find.text('Repasar apuntes'), findsOneWidget);
    final deleteTaskButton = find.byKey(
      ValueKey('calendar-day-task-delete-${createdTask['id']}'),
    );
    expect(deleteTaskButton, findsOneWidget);
    await tester.tap(deleteTaskButton);
    await tester.pumpAndSettle();
    expect(find.text('¿Eliminar esta tarea?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
    await tester.pumpAndSettle();
    final deletedTask = backend.row('tasks', id: createdTask['id'] as String);
    expect(deletedTask, isNull);

    await tester.tap(find.widgetWithText(NavigationDestination, 'Mis clases'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2º DAM').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tareas'));
    await tester.pumpAndSettle();
    expect(
      find.text('${calendarWeekdays[targetDate.weekday - 1]} · Programación'),
      findsOneWidget,
    );
    expect(find.text('Entregar práctica actualizada'), findsOneWidget);
  });
}

Future<Widget> _app() async {
  final client = await MemorySupabase().clientFor(
    uid: 'student-a',
    email: 'student@example.com',
  );
  return MaterialApp(home: HomeScreen(client: client));
}

Future<void> _createClassAndSchedule(WidgetTester tester) async {
  await tester.tap(find.text('Crear clase').first);
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextFormField).first, '2º DAM');
  await tester.enterText(find.byType(TextFormField).at(1), 'DAM2026');
  final saveButton = find.widgetWithText(FilledButton, 'Crear clase').last;
  await tester.ensureVisible(saveButton);
  await tester.tap(saveButton);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Crear horario').last);
  await tester.pumpAndSettle();
}
