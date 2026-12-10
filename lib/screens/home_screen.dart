import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/schedule.dart';
import '../models/schedule_class.dart';
import '../models/task.dart';
import '../services/app_update_service.dart';
import '../services/android_widget_service.dart';
import '../services/google_calendar_service.dart';
import '../services/task_service.dart';
import '../theme/app_theme.dart';
import 'edit_sheets.dart';
import 'settings_screen.dart';

const _desktopTimeColumnWidth = 104.0;
const _offlineSchedulePreferenceKey = 'taskdam_offline_schedule_v1';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.client,
    this.themeController,
    this.appUpdateService,
  });

  final SupabaseClient client;
  final AppThemeController? themeController;
  final AppUpdateService? appUpdateService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late final TaskService _service = TaskService(widget.client);
  final AndroidWidgetService _androidWidgetService = AndroidWidgetService();
  final GoogleCalendarService _calendarService = GoogleCalendarService();
  late User? _user = widget.client.auth.currentUser;
  StreamSubscription<AuthState>? _authSubscription;
  List<ScheduleClass> _classes = [];
  List<TaskItem> _tasks = [];
  List<ReminderItem> _reminders = [];
  List<ClassMember> _classMembers = [];
  List<TaskItem> _memberTasks = [];
  List<ReminderItem> _memberReminders = [];
  ScheduleClass? _offlineSchedule;
  String? _offlineScheduleOwnerId;
  final Set<String> _addingMemberItems = {};
  final Set<String> _addedMemberItems = {};
  bool _loadingData = false;
  bool _reloadDataWhenFinished = false;
  bool _offlineMode = false;
  int _pendingOfflineChanges = 0;
  bool _loadingClassMembers = false;
  bool _loadingMemberItems = false;
  bool _calendarBusy = false;
  bool _checkingForAppUpdate = false;
  bool _showingPasswordRecovery = false;
  bool _showTaskHistory = false;
  bool _showReminderHistory = false;
  bool _showClassMembers = false;
  bool _showStandaloneCalendar = false;
  bool _showProductivityStatistics = false;
  bool _showOfflineSchedule = false;
  int _homeTab = 0;
  int _tab = 0;
  late final AppThemeController _fallbackThemeController = AppThemeController();
  int _selectedDay = (DateTime.now().weekday - 1).clamp(0, 4).toInt();
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _calendarSelectedDate =
      DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  DateTime _memberCalendarMonth =
      DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _memberCalendarSelectedDate =
      DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  final GlobalKey _memberCalendarActivitiesKey = GlobalKey();
  String _calendarClassFilter = '__all__';
  String? _draggingCalendarTaskId;
  String? _selectedClassId;
  String? _selectedMemberId;
  bool _editingSchedule = false;
  String? _pendingWidgetShortcut;

  ScheduleClass? get _selectedClass {
    final id = _selectedClassId;
    if (id == null) return null;
    for (final classItem in _classes) {
      if (classItem.id == id) return classItem;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _androidWidgetService.setShortcutHandler(_handleAndroidWidgetShortcut);
    _authSubscription = widget.client.auth.onAuthStateChange.listen((event) {
      final user = event.session?.user;
      final previousUserId = _user?.id;
      if (event.event == AuthChangeEvent.passwordRecovery &&
          !_showingPasswordRecovery) {
        _showingPasswordRecovery = true;
        unawaited(_showPasswordUpdate());
      }
      if (!mounted) return;
      setState(() => _user = user);
      if (user == null) {
        unawaited(_refreshAndroidWidget(
          classes: const [],
          tasks: const [],
        ));
        _calendarService.pauseForSupabaseSignOut();
        setState(() {
          _showStandaloneCalendar = false;
          _showProductivityStatistics = false;
          _showClassMembers = false;
          _classes = [];
          _selectedClassId = null;
          _tasks = [];
          _reminders = [];
          _offlineMode = false;
          _pendingOfflineChanges = 0;
          _showOfflineSchedule = _offlineSchedule != null;
        });
        if (_offlineSchedule == null) unawaited(_loadOfflineSchedule());
      } else {
        if (previousUserId != user.id) {
          unawaited(_refreshAndroidWidget(
            classes: const [],
            tasks: const [],
          ));
        }
        setState(() {
          _showOfflineSchedule = false;
          if (previousUserId != user.id) {
            _showProductivityStatistics = false;
            _classes = [];
            _selectedClassId = null;
            _tasks = [];
            _reminders = [];
            _offlineMode = false;
            _pendingOfflineChanges = 0;
          }
          if (_offlineScheduleOwnerId != null &&
              _offlineScheduleOwnerId != user.id) {
            _offlineSchedule = null;
            _offlineScheduleOwnerId = null;
          }
        });
        unawaited(_loadOfflineSchedule());
        unawaited(_loadData());
      }
    });
    if (_user != null) {
      unawaited(_loadOfflineSchedule());
      unawaited(_loadData());
    } else {
      unawaited(_loadOfflineSchedule());
      unawaited(_refreshAndroidWidget(
        classes: const [],
        tasks: const [],
      ));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_consumeAndroidWidgetShortcut());
    });
    if (widget.appUpdateService != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_checkForAppUpdate());
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _androidWidgetService.clearShortcutHandler();
    _authSubscription?.cancel();
    if (widget.themeController == null) _fallbackThemeController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final user = _user;
    if (!mounted || user == null) return;
    if (_loadingData) {
      _reloadDataWhenFinished = true;
      return;
    }
    setState(() => _loadingData = true);
    try {
      final conflicts = await _service.syncPendingChanges();
      final results = await Future.wait([
        _service.loadClasses(),
        _service.loadTasks(),
        _service.loadReminders(),
      ]);
      if (!mounted || _user?.id != user.id) return;
      await _service.cacheUserData(
        classes: results[0] as List<ScheduleClass>,
        tasks: results[1] as List<TaskItem>,
        reminders: results[2] as List<ReminderItem>,
      );
      final cached = await _service.loadOfflineData();
      if (cached == null) {
        throw StateError(
            'No se pudieron guardar los datos en este dispositivo.');
      }
      setState(() {
        _classes = cached.classes;
        _tasks = cached.tasks;
        _reminders = cached.reminders;
        _offlineMode = false;
        _pendingOfflineChanges = cached.pendingMutationCount;
        if (_selectedClassId != null &&
            !_classes.any((item) => item.id == _selectedClassId)) {
          _selectedClassId = null;
        }
        if (_calendarClassFilter != '__all__' &&
            !_classes.any((item) => item.id == _calendarClassFilter)) {
          _calendarClassFilter = '__all__';
        }
      });
      await _refreshAndroidWidget(
        classes: cached.classes,
        tasks: cached.tasks,
      );
      final selectedSchedule = _classes
          .where((item) => item.id == _selectedClassId && item.hasSchedule)
          .firstOrNull;
      if (selectedSchedule != null) {
        await _saveOfflineSchedule(selectedSchedule, user.id);
      }
      if (conflicts.isNotEmpty) {
        await _resolveOfflineConflicts(conflicts);
      }
    } catch (error) {
      if (!mounted || _user?.id != user.id) return;
      if (_service.isNetworkError(error)) {
        try {
          final cached = await _service.loadOfflineData();
          if (cached != null) {
            final wasOffline = _offlineMode;
            setState(() {
              _classes = cached.classes;
              _tasks = cached.tasks;
              _reminders = cached.reminders;
              _offlineMode = true;
              _pendingOfflineChanges = cached.pendingMutationCount;
            });
            await _refreshAndroidWidget(
              classes: cached.classes,
              tasks: cached.tasks,
            );
            if (!wasOffline) {
              _showMessage(
                'Sin conexión. Se muestran los datos guardados en este dispositivo.',
              );
            }
          } else {
            _showMessage(
              'No se pudieron cargar tus datos y todavía no hay una copia local: $error',
            );
          }
        } catch (cacheError) {
          _showMessage('No se pudieron leer tus datos guardados: $cacheError');
        }
      } else {
        _showMessage('No se pudieron cargar tus datos: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _loadingData = false);
        final shortcut = _pendingWidgetShortcut;
        if (shortcut != null) {
          _pendingWidgetShortcut = null;
          unawaited(_handleAndroidWidgetShortcut(shortcut));
        }
        if (_reloadDataWhenFinished) {
          _reloadDataWhenFinished = false;
          unawaited(_loadData());
        }
      }
    }
  }

  Future<void> _refreshAndroidWidget({
    List<ScheduleClass>? classes,
    List<TaskItem>? tasks,
  }) async {
    try {
      await _androidWidgetService.update(
        classes: classes ?? _classes,
        tasks: tasks ?? _tasks,
      );
    } catch (error) {
      _showMessage('No se pudo actualizar el widget de Android: $error');
    }
  }

  Future<void> _consumeAndroidWidgetShortcut() async {
    try {
      final action = await _androidWidgetService.consumeShortcut();
      if (action != null) await _handleAndroidWidgetShortcut(action);
    } catch (error) {
      _showMessage('No se pudo abrir el acceso del widget: $error');
    }
  }

  Future<void> _handleAndroidWidgetShortcut(String action) async {
    if (!mounted) return;
    if (action != 'schedule' && action != 'tasks') {
      throw ArgumentError.value(
          action, 'action', 'Acceso de widget desconocido');
    }
    if (_loadingData) {
      _pendingWidgetShortcut = action;
      return;
    }

    final classItem = _classes.where((item) => item.hasSchedule).firstOrNull ??
        _classes.firstOrNull;
    if (classItem == null &&
        action == 'schedule' &&
        _offlineSchedule != null &&
        _user == null) {
      setState(() => _showOfflineSchedule = true);
      return;
    }
    setState(() {
      _showOfflineSchedule = false;
      _showStandaloneCalendar = false;
      _showClassMembers = false;
      _selectedMemberId = null;
      _selectedClassId = classItem?.id;
      _homeTab = 0;
      _tab = action == 'tasks' ? 1 : 0;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _user != null &&
        (_offlineMode || _pendingOfflineChanges > 0)) {
      unawaited(_loadData());
    }
  }

  Future<void> _resolveOfflineConflicts(
    List<OfflineSyncConflict> conflicts,
  ) async {
    for (final conflict in conflicts) {
      var currentConflict = conflict;
      while (mounted) {
        if (!mounted) return;
        final localSummary = _offlineRowSummary(
          currentConflict.mutation.local,
          deletedLabel: 'Eliminado en este dispositivo',
        );
        final serverSummary = _offlineRowSummary(
          currentConflict.serverRow,
          deletedLabel: 'Eliminado en el servidor',
        );
        final keepLocal = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Cambios sin conexión en conflicto'),
            content: Text(
              'Este elemento se modificó tanto en este dispositivo como en el servidor.\n\nEn este dispositivo: $localSummary\n\nEn el servidor: $serverSummary',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Decidir más tarde'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Usar versión del servidor'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Mantener mis cambios'),
              ),
            ],
          ),
        );
        if (!mounted || keepLocal == null) return;
        try {
          final changedConflict = await _service.resolveOfflineConflict(
            currentConflict,
            keepLocal: keepLocal,
          );
          if (changedConflict != null) {
            currentConflict = changedConflict;
            continue;
          }
          final cached = await _service.loadOfflineData();
          if (cached != null) {
            setState(() {
              _classes = cached.classes;
              _tasks = cached.tasks;
              _reminders = cached.reminders;
              _pendingOfflineChanges = cached.pendingMutationCount;
            });
            await _refreshAndroidWidget(
              classes: cached.classes,
              tasks: cached.tasks,
            );
          }
          break;
        } catch (error) {
          _showMessage('No se pudo resolver el conflicto: $error');
          return;
        }
      }
    }
  }

  String _offlineRowSummary(
    Map<String, dynamic>? row, {
    required String deletedLabel,
  }) {
    if (row == null) return deletedLabel;
    final subject = row['subject'] as String? ?? 'Elemento';
    final message = row['message'] as String? ?? '';
    return message.isEmpty ? subject : '$subject: $message';
  }

  Future<void> _saveOfflineSchedule(
    ScheduleClass schedule,
    String userId,
  ) async {
    if (!schedule.hasSchedule) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        _offlineSchedulePreferenceKey,
        jsonEncode({
          'owner_id': userId,
          'schedule': {
            'id': schedule.id,
            'name': schedule.name,
            'has_schedule': schedule.hasSchedule,
            'subjects':
                schedule.subjects.map((subject) => subject.toMap()).toList(),
            'cells': schedule.cells,
            'times': schedule.times,
          },
        }),
      );
      if (!mounted) return;
      setState(() {
        _offlineSchedule = schedule;
        _offlineScheduleOwnerId = userId;
        if (_user == null) _showOfflineSchedule = true;
      });
    } catch (error) {
      _showMessage('No se pudo guardar una copia local del horario: $error');
    }
  }

  Future<void> _loadOfflineSchedule() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encodedSchedule =
          preferences.getString(_offlineSchedulePreferenceKey);
      if (encodedSchedule == null) return;
      final cachedData =
          Map<String, dynamic>.from(jsonDecode(encodedSchedule) as Map);
      final ownerId = cachedData['owner_id'] as String?;
      if (ownerId == null) {
        throw const FormatException('Falta el propietario del horario.');
      }
      if (_user != null && _user?.id != ownerId) {
        await preferences.remove(_offlineSchedulePreferenceKey);
        if (mounted) {
          setState(() {
            _offlineSchedule = null;
            _offlineScheduleOwnerId = null;
          });
        }
        return;
      }
      final schedule = ScheduleClass.fromMap(
        Map<String, dynamic>.from(cachedData['schedule'] as Map),
      );
      if (!schedule.hasSchedule) return;
      if (!mounted) return;
      setState(() {
        _offlineSchedule = schedule;
        _offlineScheduleOwnerId = ownerId;
        if (_user == null) _showOfflineSchedule = true;
      });
    } catch (error) {
      _showMessage(
          'No se pudo leer el horario guardado en este dispositivo: $error');
    }
  }

  Future<void> _addCalendarTask() async {
    if (_user == null) {
      _showMessage('Inicia sesión para añadir tareas y exámenes.');
      await _showAccount();
      return;
    }
    if (_classes.isEmpty) {
      _showMessage('Crea o busca una clase antes de añadir una tarea.');
      return;
    }
    ScheduleClass? classItem;
    if (_calendarClassFilter != '__all__') {
      classItem =
          _classes.where((item) => item.id == _calendarClassFilter).firstOrNull;
    } else if (_classes.length == 1) {
      classItem = _classes.single;
    } else {
      classItem = await showModalBottomSheet<ScheduleClass>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Text('Elige una clase',
                    style: Theme.of(context).textTheme.titleLarge),
              ),
              for (final item in _classes)
                ListTile(
                  leading: const Icon(Icons.class_outlined),
                  title: Text(item.name),
                  subtitle: Text('${item.subjects.length} asignaturas'),
                  enabled: item.subjects.isNotEmpty,
                  onTap: () => Navigator.pop(context, item),
                ),
            ],
          ),
        ),
      );
    }
    if (!mounted || classItem == null) return;
    if (classItem.subjects.isEmpty) {
      _showMessage('Añade una asignatura a la clase antes de crear tareas.');
      return;
    }
    final selectedDate = _calendarSelectedDate;
    await _editTask(
      day: calendarWeekdays[selectedDate.weekday - 1],
      subject: classItem.subjects.first.name,
      weekStart: mondayOf(selectedDate),
      taskClass: classItem,
    );
  }

  Future<void> _perform(
    Future<void> Function() operation, {
    VoidCallback? onSuccess,
  }) async {
    try {
      await operation();
      await _loadData();
      if (!mounted) return;
      onSuccess?.call();
      if (_pendingOfflineChanges > 0) {
        _showMessage(
          'Guardado en este dispositivo; quedan cambios por sincronizar.',
        );
      } else {
        _showMessage('Cambios guardados.');
      }
    } catch (error) {
      _showMessage('No se pudo guardar el cambio: $error');
    }
  }

  Future<bool> _ensureSignedIn(String message) async {
    if (_user != null) return true;
    _showMessage(message);
    await _showAccount();
    return _user != null;
  }

  Future<void> _createClass() async {
    if (!await _ensureSignedIn('Inicia sesión para crear tus clases.')) return;
    if (!mounted) return;
    final draft = await showModalBottomSheet<ClassDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => ClassEditorSheet(
        scheduleTemplates:
            _classes.where((classItem) => classItem.hasSchedule).toList(),
      ),
    );
    if (!mounted || draft == null) return;
    try {
      final scheduleTemplate = _classes
          .where((classItem) => classItem.id == draft.scheduleTemplateId)
          .firstOrNull;
      final id = await _service.createClass(
        draft.name,
        draft.accessCode!,
        scheduleTemplate: scheduleTemplate,
      );
      if (!mounted) return;
      setState(() {
        _selectedClassId = id;
        _showClassMembers = false;
        _tab = 0;
      });
      await _loadData();
    } catch (error) {
      _showMessage('No se pudo crear la clase: $error');
    }
  }

  Future<void> _joinClass() async {
    if (!await _ensureSignedIn('Inicia sesión para buscar una clase.')) return;
    if (!mounted) return;
    final accessCode = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const AccessCodeSheet(),
    );
    if (!mounted || accessCode == null) return;
    try {
      final id = await _service.joinClass(accessCode);
      if (!mounted) return;
      setState(() {
        _selectedClassId = id;
        _showClassMembers = false;
        _tab = 0;
      });
      await _loadData();
    } catch (error) {
      _showMessage('No se pudo acceder a la clase: $error');
    }
  }

  Future<void> _editClassName() async {
    final classItem = _selectedClass;
    if (classItem == null) return;
    if (!await _ensureSignedIn('Inicia sesión para editar la clase.')) return;
    if (!mounted) return;
    final draft = await showModalBottomSheet<ClassDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => ClassEditorSheet(initialName: classItem.name),
    );
    if (!mounted || draft == null) return;
    await _perform(() => _service.renameClass(classItem.id, draft.name));
  }

  Future<void> _createSchedule() async {
    final classItem = _selectedClass;
    if (classItem == null) return;
    if (!await _ensureSignedIn('Inicia sesión para crear el horario.')) return;
    await _perform(() => _service.createSchedule(classItem.id));
  }

  Future<void> _createSubject() async {
    final classItem = _selectedClass;
    if (classItem == null || classItem.isComplete) return;
    if (!await _ensureSignedIn('Inicia sesión para crear asignaturas.')) return;
    if (!mounted) return;
    final draft = await showModalBottomSheet<SubjectDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const SubjectEditorSheet(),
    );
    if (!mounted || draft == null) return;
    final color = _colorHex(draft.color);
    await _perform(() => _service.saveSubject(
          classId: classItem.id,
          name: draft.name,
          teacher: draft.teacher,
          color: color,
        ));
  }

  Future<void> _editSubjects() async {
    final classItem = _selectedClass;
    if (classItem == null || classItem.subjects.isEmpty) return;
    if (!await _ensureSignedIn('Inicia sesión para editar asignaturas.')) {
      return;
    }
    if (!mounted) return;
    final subject = await showModalBottomSheet<ClassSubject>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
              child: Text('Editar asignaturas',
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final item in classItem.subjects)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: _parseColor(item.color),
                ),
                title: Text(item.name),
                subtitle: Text(item.teacher),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => Navigator.pop(context, item),
              ),
          ],
        ),
      ),
    );
    if (!mounted || subject == null) return;
    final draft = await showModalBottomSheet<SubjectDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SubjectEditorSheet(subject: subject),
    );
    if (!mounted || draft == null) return;
    await _perform(() => _service.updateSubject(
          classId: classItem.id,
          subjectId: subject.id,
          name: draft.name,
          teacher: draft.teacher,
          color: _colorHex(draft.color),
        ));
  }

  Future<void> _editScheduleTimes() async {
    final classItem = _selectedClass;
    if (classItem == null) return;
    if (!await _ensureSignedIn('Inicia sesión para editar las horas.')) return;
    if (!mounted) return;
    final times = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) =>
          ScheduleTimesEditorSheet(initialTimes: classItem.times),
    );
    if (!mounted || times == null) return;
    await _perform(() => _service.updateScheduleTimes(
          classId: classItem.id,
          times: times,
        ));
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showAccount() async {
    if (_user != null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => AuthSheet(client: widget.client),
    );
  }

  Future<void> _showPasswordUpdate() async {
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => _PasswordUpdateDialog(client: widget.client),
      );
    } finally {
      _showingPasswordRecovery = false;
    }
  }

  Future<void> _checkForAppUpdate({bool showUpToDateMessage = false}) async {
    final service = widget.appUpdateService;
    if (service == null || _checkingForAppUpdate) return;
    setState(() => _checkingForAppUpdate = true);
    try {
      final update = await service.checkForUpdate();
      if (!mounted) return;
      if (update == null) {
        if (showUpToDateMessage) {
          _showMessage('Ya tienes la versión más reciente.');
        }
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.system_update_alt),
          title: const Text('Actualización nueva'),
          content: Text(
            '${update.name}\n\nPuedes descargarla ahora. Android te pedirá confirmar la instalación.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(dialogContext);
                unawaited(_downloadAndInstallUpdate(update));
              },
              icon: const Icon(Icons.download),
              label: const Text('Actualizar'),
            ),
          ],
        ),
      );
    } catch (error) {
      _showMessage('No se pudo comprobar si hay actualizaciones: $error');
    } finally {
      if (mounted) setState(() => _checkingForAppUpdate = false);
    }
  }

  Future<void> _downloadAndInstallUpdate(AppUpdate update) async {
    final progress = ValueNotifier<double?>(null);
    final status = ValueNotifier<String>('Preparando la descarga…');
    final progressDialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: ValueListenableBuilder<String>(
          valueListenable: status,
          builder: (context, message, _) => ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (context, value, _) => AlertDialog(
              title: const Text('Actualizando TaskDAM'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: value),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(progressDialog);

    String? failure;
    try {
      final service = widget.appUpdateService!;
      status.value = 'Descargando actualización…';
      final apkPath = await service.downloadUpdate(
        update,
        onProgress: (value) => progress.value = value,
      );
      status.value = 'Abriendo el instalador de Android…';
      progress.value = null;
      await service.installApk(apkPath);
    } catch (error) {
      failure = 'No se pudo instalar la actualización: $error';
    } finally {
      if (mounted) {
        await Navigator.of(context, rootNavigator: true).maybePop();
      }
      await progressDialog;
      progress.dispose();
      status.dispose();
    }
    if (failure != null) _showMessage(failure);
  }

  Future<void> _openSettings() async {
    final themeController = widget.themeController ?? _fallbackThemeController;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => SettingsScreen(
          client: widget.client,
          themeController: themeController,
          isCalendarConnected: () => _calendarService.isConnected,
          isCalendarBusy: () => _calendarBusy,
          onToggleCalendar: _toggleGoogleCalendar,
          onCheckForUpdates: widget.appUpdateService == null
              ? null
              : () => _checkForAppUpdate(showUpToDateMessage: true),
        ),
      ),
    );
  }

  Future<void> _toggleGoogleCalendar() async {
    final email = _user?.email;
    if (email == null || _calendarBusy) return;
    setState(() => _calendarBusy = true);
    try {
      if (_calendarService.isConnected) {
        await _calendarService.disconnect();
        _showMessage('Google Calendar desconectado.');
        return;
      }
      final connectedEmail = await _calendarService.connect(email);
      if (connectedEmail == null) return;
      for (final task in _tasks) {
        await _calendarService.syncTask(task, update: true);
      }
      _showMessage('Google Calendar conectado: $connectedEmail.');
    } catch (error) {
      _showMessage('No se pudo sincronizar Google Calendar: $error');
    } finally {
      if (mounted) setState(() => _calendarBusy = false);
    }
  }

  Future<void> _editTask({
    required String day,
    required String subject,
    TaskItem? task,
    DateTime? weekStart,
    ScheduleClass? taskClass,
  }) async {
    if (_user == null) {
      _showMessage('Inicia sesión para añadir tareas y exámenes.');
      await _showAccount();
      return;
    }
    final classItem = taskClass ??
        _selectedClass ??
        _classes.where((item) => item.id == task?.scheduleId).firstOrNull;
    if (classItem == null && task == null) {
      _showMessage('Crea al menos una asignatura antes de añadir tareas.');
      return;
    }
    if (classItem?.subjects.isEmpty == true && task == null) {
      _showMessage('Crea al menos una asignatura antes de añadir tareas.');
      return;
    }
    final draft = await showModalBottomSheet<TaskDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => TaskEditorSheet(
        day: day,
        subject: subject,
        availableSubjects: classItem?.subjects ?? const [],
        task: task,
        weekStart: weekStart,
      ),
    );
    if (!mounted || draft == null) return;
    final selectedSubject = classItem?.subjects
        .where((item) => item.name == draft.subject)
        .firstOrNull;
    String? savedTaskId;
    await _perform(() async {
      savedTaskId = await _service.saveTask(
        id: task?.id,
        day: draft.day,
        subject: draft.subject,
        message: draft.message,
        color: selectedSubject?.color ?? task?.color ?? '#2787A0',
        weekStart: draft.weekStart,
        isExam: draft.isExam,
        scheduleId: task?.scheduleId ?? classItem?.id,
      );
    });
    final savedId = savedTaskId;
    if (savedId != null &&
        _calendarService.isConnected &&
        !await _service.hasPendingOfflineMutation('tasks', savedId)) {
      try {
        final savedTask = _tasks.firstWhere((item) => item.id == savedId);
        await _calendarService.syncTask(savedTask, update: task != null);
      } catch (error) {
        _showMessage(
            'La tarea se guardó, pero Calendar no se actualizó: $error');
      }
    }
  }

  Future<void> _editReminder({ReminderItem? reminder}) async {
    if (_user == null) {
      _showMessage('Inicia sesión para guardar recordatorios.');
      await _showAccount();
      return;
    }
    final draft = await showModalBottomSheet<ReminderDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => ReminderEditorSheet(
        reminder: reminder,
        availableSubjects:
            _selectedClass?.subjects.map((subject) => subject.name).toList() ??
                const [],
      ),
    );
    if (!mounted || draft == null) return;
    await _perform(() => _service.saveReminder(
          id: reminder?.id,
          subject: draft.subject,
          message: draft.message,
          scheduleId: _selectedClass?.id,
        ));
  }

  Future<void> _loadClassMembers() async {
    final classItem = _selectedClass;
    if (classItem == null) return;
    setState(() {
      _loadingClassMembers = true;
      _classMembers = [];
      _selectedMemberId = null;
      _memberTasks = [];
      _memberReminders = [];
    });
    try {
      if (classItem.accessCode.isEmpty) return;
      final members = await _service.loadClassMembers(classItem.id);
      if (mounted) setState(() => _classMembers = members);
    } catch (error) {
      _showMessage('No se pudieron cargar los usuarios de la clase: $error');
    } finally {
      if (mounted) setState(() => _loadingClassMembers = false);
    }
  }

  Future<void> _openClassMembers() async {
    setState(() {
      _showClassMembers = true;
      _tab = 3;
    });
    await _loadClassMembers();
  }

  Future<void> _selectClassMember(ClassMember member) async {
    final classItem = _selectedClass;
    if (classItem == null) return;
    setState(() {
      _selectedMemberId = member.id;
      _loadingMemberItems = true;
      _memberTasks = [];
      _memberReminders = [];
      final today = DateTime.now();
      _memberCalendarMonth = DateTime(today.year, today.month);
      _memberCalendarSelectedDate =
          DateTime(today.year, today.month, today.day);
    });
    try {
      final results = await Future.wait([
        _service.loadMemberTasks(classId: classItem.id, memberId: member.id),
        _service.loadMemberReminders(
            classId: classItem.id, memberId: member.id),
      ]);
      if (!mounted) return;
      setState(() {
        _memberTasks = results[0] as List<TaskItem>;
        _memberReminders = results[1] as List<ReminderItem>;
      });
    } catch (error) {
      _showMessage('No se pudieron consultar sus apuntes: $error');
    } finally {
      if (mounted) setState(() => _loadingMemberItems = false);
    }
  }

  String _memberItemKey(String type, String id) =>
      '${_selectedClassId ?? ''}:${_selectedMemberId ?? ''}:$type:$id';

  Future<void> _addMemberTaskToSchedule(TaskItem task) async {
    final classItem = _selectedClass;
    final currentUser = _user;
    final memberId = _selectedMemberId;
    if (classItem == null ||
        currentUser == null ||
        memberId == null ||
        memberId == currentUser.id) {
      return;
    }

    final key = _memberItemKey('task', task.id);
    if (_addingMemberItems.contains(key) || _addedMemberItems.contains(key)) {
      return;
    }
    setState(() => _addingMemberItems.add(key));
    String? savedTaskId;
    try {
      final subject = classItem.subjects
          .where((item) => item.name == task.subject)
          .firstOrNull;
      await _perform(() async {
        savedTaskId = await _service.saveTask(
          day: task.day,
          subject: task.subject,
          message: task.message,
          color: subject?.color ?? task.color,
          weekStart: task.weekStart,
          isExam: task.isExam,
          scheduleId: classItem.id,
        );
      });
      if (savedTaskId == null || !mounted) return;
      setState(() => _addedMemberItems.add(key));
      if (_calendarService.isConnected) {
        try {
          final savedTask = _tasks.firstWhere((item) => item.id == savedTaskId);
          await _calendarService.syncTask(savedTask, update: false);
        } catch (error) {
          _showMessage(
              'La tarea se agregó al horario, pero Google Calendar no se actualizó: $error');
        }
      }
    } finally {
      if (mounted) setState(() => _addingMemberItems.remove(key));
    }
  }

  Future<void> _addMemberReminderToSchedule(ReminderItem reminder) async {
    final classItem = _selectedClass;
    final currentUser = _user;
    final memberId = _selectedMemberId;
    if (classItem == null ||
        currentUser == null ||
        memberId == null ||
        memberId == currentUser.id) {
      return;
    }

    final key = _memberItemKey('reminder', reminder.id);
    if (_addingMemberItems.contains(key) || _addedMemberItems.contains(key)) {
      return;
    }
    setState(() => _addingMemberItems.add(key));
    var saved = false;
    try {
      await _perform(() async {
        await _service.saveReminder(
          subject: reminder.subject,
          message: reminder.message,
          scheduleId: classItem.id,
        );
        saved = true;
      });
      if (saved && mounted) setState(() => _addedMemberItems.add(key));
    } finally {
      if (mounted) setState(() => _addingMemberItems.remove(key));
    }
  }

  Future<bool> _confirmDelete(String title) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: const Text('Esta acción no se puede deshacer.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Eliminar'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _deleteTask(TaskItem task) async {
    if (!await _confirmDelete('¿Eliminar esta tarea?')) return;
    await _perform(() async {
      await _service.deleteTask(task.id);
      if (_calendarService.isConnected &&
          !await _service.hasPendingOfflineMutation('tasks', task.id)) {
        await _calendarService.deleteTask(task.id);
      }
    });
  }

  Future<void> _deleteClass(ScheduleClass classItem) async {
    final shouldLeave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('¿Salir de "${classItem.name}"?'),
            content: const Text(
                'La clase seguirá disponible para sus demás miembros.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Salir'),
              ),
            ],
          ),
        ) ??
        false;
    if (!shouldLeave) {
      return;
    }
    await _perform(() => _service.deleteClass(classItem.id));
  }

  Future<void> _deleteReminder(ReminderItem reminder) async {
    if (!await _confirmDelete('¿Eliminar este recordatorio?')) return;
    await _perform(() => _service.deleteReminder(reminder.id));
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Horario',
      'Tareas y exámenes',
      'Recordatorios',
      'Usuarios de la clase',
    ];
    final isDesktop = MediaQuery.sizeOf(context).width >= 1100;
    final activeClass = _selectedClass;
    return Scaffold(
      appBar: AppBar(
        leading: _showProductivityStatistics
            ? IconButton(
                tooltip: 'Volver al inicio',
                onPressed: () =>
                    setState(() => _showProductivityStatistics = false),
                icon: const Icon(Icons.arrow_back),
              )
            : _showOfflineSchedule
                ? IconButton(
                    tooltip: 'Volver al inicio',
                    onPressed: () =>
                        setState(() => _showOfflineSchedule = false),
                    icon: const Icon(Icons.arrow_back),
                  )
                : activeClass == null
                    ? null
                    : IconButton(
                        tooltip: _showStandaloneCalendar || _showClassMembers
                            ? 'Volver a la clase'
                            : 'Volver a mis clases',
                        onPressed: () => setState(() {
                          if (_showStandaloneCalendar) {
                            _showStandaloneCalendar = false;
                          } else if (_showClassMembers) {
                            _showClassMembers = false;
                            _selectedMemberId = null;
                            _tab = 0;
                          } else {
                            _selectedClassId = null;
                            _editingSchedule = false;
                            _homeTab = 0;
                            _tab = 0;
                          }
                        }),
                        icon: const Icon(Icons.arrow_back),
                      ),
        title: Row(
          children: [
            const _TaskDamLogo(size: 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _showProductivityStatistics
                        ? 'Estadísticas'
                        : _showOfflineSchedule && _offlineSchedule != null
                            ? _offlineSchedule!.name
                            : activeClass == null || _showStandaloneCalendar
                                ? 'TaskDAM'
                                : activeClass.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  Text(
                    _showProductivityStatistics
                        ? 'Tu progreso académico'
                        : _user != null && _offlineMode
                            ? 'Sin conexión · cambios locales'
                            : _pendingOfflineChanges > 0
                                ? '$_pendingOfflineChanges ${_pendingOfflineChanges == 1 ? 'cambio pendiente' : 'cambios pendientes'} de sincronizar'
                                : activeClass == null
                                    ? _showOfflineSchedule
                                        ? 'Horario guardado · Solo lectura'
                                        : _homeTab == 0
                                            ? 'Mis clases'
                                            : 'Calendario'
                                    : _showStandaloneCalendar
                                        ? 'Calendario'
                                        : _showClassMembers || _tab == 3
                                            ? 'Usuarios de la clase'
                                            : !activeClass.hasSchedule
                                                ? 'Configura tu horario'
                                                : isDesktop
                                                    ? 'Horario · Tareas · Recordatorios'
                                                    : titles[_tab],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (!_showProductivityStatistics &&
              activeClass != null &&
              !_showStandaloneCalendar)
            IconButton(
              tooltip: 'Abrir calendario',
              onPressed: () => setState(() => _showStandaloneCalendar = true),
              icon: const Icon(Icons.calendar_month_outlined),
            ),
          if (activeClass != null &&
              !_showProductivityStatistics &&
              isDesktop &&
              !_showStandaloneCalendar &&
              !_offlineMode)
            IconButton(
              tooltip: 'Usuarios de la clase',
              onPressed: _openClassMembers,
              icon: const Icon(Icons.groups_outlined),
            ),
          if (activeClass != null &&
              !_showProductivityStatistics &&
              !_showStandaloneCalendar &&
              !_offlineMode)
            IconButton(
              tooltip: 'Editar nombre de la clase',
              onPressed: _editClassName,
              icon: const Icon(Icons.edit_outlined),
            ),
          if (_offlineMode || _pendingOfflineChanges > 0)
            IconButton(
              tooltip: 'Sincronizar cambios pendientes',
              onPressed: _loadingData ? null : () => unawaited(_loadData()),
              icon: const Icon(Icons.sync),
            ),
          if (_loadingData)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Ajustes',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: _showProductivityStatistics
          ? _buildProductivityStatistics()
          : _showOfflineSchedule
              ? _buildOfflineSchedule()
              : _showStandaloneCalendar
                  ? _buildCalendar()
                  : activeClass == null
                      ? _homeTab == 0
                          ? _buildClassHome()
                          : _buildCalendar()
                      : isDesktop
                          ? _showClassMembers
                              ? _buildClassMembers()
                              : _buildDesktopDashboard()
                          : IndexedStack(
                              index: _tab,
                              children: [
                                _buildSchedule(readOnly: _offlineMode),
                                _buildTasks(),
                                _buildReminders(),
                                _buildClassMembers(),
                              ],
                            ),
      floatingActionButton: !_showProductivityStatistics &&
              !_showStandaloneCalendar &&
              activeClass != null &&
              activeClass.hasSchedule &&
              activeClass.subjects.isNotEmpty &&
              !isDesktop &&
              _tab == 1 &&
              _user != null
          ? FloatingActionButton.extended(
              onPressed: () => _editTask(
                day: weekdays[_selectedDay],
                subject: activeClass.subjects.first.name,
              ),
              icon: const Icon(Icons.add),
              label: const Text('Añadir tarea'),
            )
          : activeClass != null &&
                  activeClass.hasSchedule &&
                  !isDesktop &&
                  _tab == 2 &&
                  _user != null
              ? FloatingActionButton.extended(
                  onPressed: () => _editReminder(),
                  icon: const Icon(Icons.add),
                  label: const Text('Añadir recordatorio'),
                )
              : null,
      bottomNavigationBar: _showProductivityStatistics || _showOfflineSchedule
          ? null
          : activeClass == null
              ? NavigationBar(
                  selectedIndex: _homeTab,
                  onDestinationSelected: (index) =>
                      setState(() => _homeTab = index),
                  destinations: const [
                    NavigationDestination(
                        icon: Icon(Icons.class_outlined), label: 'Mis clases'),
                    NavigationDestination(
                        icon: Icon(Icons.calendar_month_outlined),
                        label: 'Calendario'),
                  ],
                )
              : isDesktop
                  ? null
                  : NavigationBarTheme(
                      data: NavigationBarThemeData(
                        labelTextStyle: WidgetStateProperty.resolveWith(
                          (_) =>
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    fontSize: 9,
                                    height: 1,
                                    letterSpacing: -0.5,
                                  ),
                        ),
                      ),
                      child: NavigationBar(
                        selectedIndex: _showStandaloneCalendar ? 4 : _tab,
                        onDestinationSelected: (index) {
                          setState(() {
                            _showStandaloneCalendar = index == 4;
                            if (index < 4) {
                              _tab = index;
                              _showClassMembers = index == 3;
                            }
                          });
                          if (index == 3) unawaited(_loadClassMembers());
                        },
                        destinations: const [
                          NavigationDestination(
                              icon: Icon(Icons.view_week_outlined),
                              label: 'Horario'),
                          NavigationDestination(
                              icon: Icon(Icons.checklist), label: 'Tareas'),
                          NavigationDestination(
                              icon: Icon(Icons.bookmark_border),
                              label: 'Recordatorios'),
                          NavigationDestination(
                              icon: Icon(Icons.groups_outlined),
                              label: 'Usuarios'),
                          NavigationDestination(
                              icon: Icon(Icons.calendar_month_outlined),
                              label: 'Calendario'),
                        ],
                      ),
                    ),
    );
  }

  Widget _buildClassMembers() {
    if (_offlineMode) {
      return const _EmptyState(
        icon: Icons.groups_outlined,
        message: 'La lista de usuarios necesita conexión a internet.',
      );
    }
    final classItem = _selectedClass;
    final member =
        _classMembers.where((item) => item.id == _selectedMemberId).firstOrNull;
    if (_loadingClassMembers) {
      return const Center(child: CircularProgressIndicator());
    }
    if (classItem?.accessCode.isEmpty == true) {
      return const _EmptyState(
        icon: Icons.groups_outlined,
        message:
            'Esta clase es privada y todavía no tiene una lista de usuarios.',
      );
    }
    if (member != null) {
      return _buildMemberNotes(member);
    }
    if (_classMembers.isEmpty) {
      return const _EmptyState(
        icon: Icons.groups_outlined,
        message: 'Todavía no hay usuarios en esta clase.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
      children: [
        Text('Usuarios de la clase',
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        for (final classMember in _classMembers) ...[
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person_outline)),
              title: Text(classMember.name),
              subtitle: Text(classMember.id == _user?.id
                  ? 'Tú'
                  : 'Consultar tareas y recordatorios'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _selectClassMember(classMember),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildMemberNotes(ClassMember member) {
    final pendingReminders = remindersByCreationDate(
      _memberReminders.where((reminder) => !reminder.completed),
    );
    final completedReminders = remindersByCreationDate(
      _memberReminders.where((reminder) => reminder.completed),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() {
              _selectedMemberId = null;
              _memberTasks = [];
              _memberReminders = [];
            }),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Usuarios de la clase'),
          ),
        ),
        Text(member.name, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 18),
        if (_loadingMemberItems)
          const Center(child: CircularProgressIndicator())
        else ...[
          _buildMemberCalendar(member),
          const SizedBox(height: 18),
          Text('Recordatorios', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text('Pendientes', style: Theme.of(context).textTheme.titleSmall),
          if (pendingReminders.isEmpty)
            const Text('No ha compartido recordatorios pendientes.')
          else
            for (final reminder in pendingReminders) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.bookmark_border),
                  title: Text(reminder.subject),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(reminder.message),
                      if (member.id != _user?.id)
                        _memberItemButton(
                          key: _memberItemKey('reminder', reminder.id),
                          onPressed: () =>
                              _addMemberReminderToSchedule(reminder),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          const SizedBox(height: 12),
          Text('Completados', style: Theme.of(context).textTheme.titleSmall),
          if (completedReminders.isEmpty)
            const Text('No ha compartido recordatorios completados.')
          else
            for (final reminder in completedReminders) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.bookmark_border),
                  title: Text(reminder.subject),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(reminder.message),
                      if (member.id != _user?.id)
                        _memberItemButton(
                          key: _memberItemKey('reminder', reminder.id),
                          onPressed: () =>
                              _addMemberReminderToSchedule(reminder),
                        ),
                    ],
                  ),
                  trailing: const Icon(Icons.done_all, size: 18),
                ),
              ),
            ],
        ],
      ],
    );
  }

  Widget _buildMemberCalendar(ClassMember member) {
    final firstDay =
        DateTime(_memberCalendarMonth.year, _memberCalendarMonth.month);
    final lastDay =
        DateTime(_memberCalendarMonth.year, _memberCalendarMonth.month + 1, 0);
    final gridStart = mondayOf(firstDay);
    final visibleDays =
        ((lastDay.difference(gridStart).inDays + 1 + 6) ~/ 7) * 7;
    final rows = visibleDays ~/ 7;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dayCellHeight = screenWidth < 700 ? 54.0 : 72.0;
    const maxVisibleDayTasks = 1;
    final selectedDateKey = dateKey(_memberCalendarSelectedDate);
    final tasksByDate = <String, List<TaskItem>>{};
    for (final task in _memberTasks) {
      final key = dateKey(taskDueDate(task));
      tasksByDate.putIfAbsent(key, () => []).add(task);
    }
    final selectedTasks =
        tasksByDateProximity(tasksByDate[selectedDateKey] ?? const []);
    final monthlyTaskCount = tasksByDate.entries.where((entry) {
      final date = DateTime.parse(entry.key);
      return date.year == _memberCalendarMonth.year &&
          date.month == _memberCalendarMonth.month;
    }).fold<int>(0, (totalTasks, entry) => totalTasks + entry.value.length);
    const monthNames = [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          clipBehavior: Clip.antiAlias,
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: Image.asset(
                        'icons/icon-192.png',
                        key: const ValueKey('member-calendar-app-icon'),
                        width: 38,
                        height: 38,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Calendario compartido',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$monthlyTaskCount ${monthlyTaskCount == 1 ? 'tarea' : 'tareas'} este mes · ${member.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${monthNames[_memberCalendarMonth.month - 1]} ${_memberCalendarMonth.year}',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Mes anterior del usuario',
                      visualDensity: VisualDensity.compact,
                      style: IconButton.styleFrom(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                      ),
                      onPressed: () => setState(() {
                        _memberCalendarMonth = DateTime(
                            _memberCalendarMonth.year,
                            _memberCalendarMonth.month - 1);
                        _memberCalendarSelectedDate = _memberCalendarMonth;
                      }),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: 'Mes siguiente del usuario',
                      visualDensity: VisualDensity.compact,
                      style: IconButton.styleFrom(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                      ),
                      onPressed: () => setState(() {
                        _memberCalendarMonth = DateTime(
                            _memberCalendarMonth.year,
                            _memberCalendarMonth.month + 1);
                        _memberCalendarSelectedDate = _memberCalendarMonth;
                      }),
                      icon: const Icon(Icons.chevron_right),
                    ),
                    const SizedBox(width: 4),
                    TextButton.icon(
                      onPressed: () {
                        final today = DateTime.now();
                        setState(() {
                          _memberCalendarMonth =
                              DateTime(today.year, today.month);
                          _memberCalendarSelectedDate =
                              DateTime(today.year, today.month, today.day);
                        });
                      },
                      icon: const Icon(Icons.today_outlined, size: 18),
                      label: const Text('Hoy'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    for (final day in const [
                      'LUN',
                      'MAR',
                      'MIÉ',
                      'JUE',
                      'VIE',
                      'SÁB',
                      'DOM',
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            day,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                ),
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(
                  height: rows * dayCellHeight,
                  child: GridView.builder(
                    key: const ValueKey('member-calendar-grid'),
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      mainAxisExtent: dayCellHeight,
                    ),
                    itemCount: visibleDays,
                    itemBuilder: (context, index) {
                      final date = gridStart.add(Duration(days: index));
                      final tasks = tasksByDate[dateKey(date)] ?? const [];
                      final visibleTasks =
                          tasks.take(maxVisibleDayTasks).toList();
                      final isCurrentMonth =
                          date.month == _memberCalendarMonth.month &&
                              date.year == _memberCalendarMonth.year;
                      final isSelected = dateKey(date) == selectedDateKey;
                      final isToday = dateKey(date) == dateKey(DateTime.now());
                      final colors = Theme.of(context).colorScheme;
                      return Semantics(
                        label:
                            '${calendarWeekdays[date.weekday - 1]} ${date.day}, ${tasks.length} ${tasks.length == 1 ? 'tarea' : 'tareas'}',
                        selected: isSelected,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Material(
                            color: isSelected
                                ? colors.primaryContainer
                                : isToday
                                    ? colors.primary.withValues(alpha: 0.08)
                                    : isCurrentMonth
                                        ? colors.surfaceContainerLowest
                                        : colors.surfaceContainerLow,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: isSelected
                                    ? colors.primary
                                    : isToday
                                        ? colors.primary.withValues(alpha: 0.65)
                                        : colors.outlineVariant
                                            .withValues(alpha: 0.7),
                                width: isSelected ? 1.5 : 0.7,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: ValueKey(
                                  'member-calendar-date-${member.id}-${dateKey(date)}'),
                              onTap: () => _selectMemberCalendarDate(
                                date,
                                isCurrentMonth,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                        width: 25,
                                        height: 25,
                                        alignment: Alignment.center,
                                        decoration: isToday
                                            ? BoxDecoration(
                                                color: colors.primary,
                                                shape: BoxShape.circle,
                                              )
                                            : null,
                                        child: Text(
                                          '${date.day}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium
                                              ?.copyWith(
                                                color: !isCurrentMonth
                                                    ? colors.onSurfaceVariant
                                                    : isToday
                                                        ? colors.onPrimary
                                                        : isSelected
                                                            ? colors
                                                                .onPrimaryContainer
                                                            : null,
                                                fontWeight:
                                                    isSelected || isToday
                                                        ? FontWeight.w800
                                                        : FontWeight.w500,
                                              ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    for (final task in visibleTasks)
                                      Container(
                                        margin:
                                            const EdgeInsets.only(bottom: 2),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: _parseColor(task.color)
                                              .withValues(alpha: 0.88),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                        child: Text(
                                          task.isExam
                                              ? 'Examen · ${task.subject}'
                                              : '${task.subject}: ${task.message}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                height: 1.1,
                                                color: Colors.black87,
                                                fontWeight: FontWeight.w600,
                                                decoration: task.completed
                                                    ? TextDecoration.lineThrough
                                                    : null,
                                              ),
                                        ),
                                      ),
                                    if (screenWidth >= 700 &&
                                        tasks.length > maxVisibleDayTasks)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 2),
                                        child: Text(
                                          '+${tasks.length - maxVisibleDayTasks} más',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                color: colors.primary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          key: _memberCalendarActivitiesKey,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                key: const ValueKey('member-calendar-selected-day-header'),
                children: [
                  Icon(
                    Icons.event_available_outlined,
                    size: 19,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${calendarWeekdays[_memberCalendarSelectedDate.weekday - 1]} · ${DateFormat('dd/MM/yyyy').format(_memberCalendarSelectedDate)}',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Text(
                    '${selectedTasks.length} ${selectedTasks.length == 1 ? 'tarea' : 'tareas'}',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (selectedTasks.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Sin tareas para este día',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                )
              else
                for (final task in selectedTasks) ...[
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      key: ValueKey('member-calendar-task-${task.id}'),
                      dense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      leading: CircleAvatar(
                        radius: 17,
                        backgroundColor: task.isExam
                            ? Theme.of(context).colorScheme.tertiary
                            : Theme.of(context).colorScheme.primary,
                        child: Icon(
                          task.isExam ? Icons.school_outlined : Icons.checklist,
                          size: 21,
                          color: task.isExam
                              ? Theme.of(context).colorScheme.onTertiary
                              : Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                      title: Text(
                        task.subject,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${task.isExam ? 'Examen' : 'Tarea'} · ${task.message}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (member.id != _user?.id)
                            _memberItemButton(
                              key: _memberItemKey('task', task.id),
                              onPressed: () => _addMemberTaskToSchedule(task),
                            ),
                        ],
                      ),
                      trailing: task.completed
                          ? Icon(
                              Icons.done_all_rounded,
                              size: 19,
                              color: Theme.of(context).colorScheme.primary,
                            )
                          : null,
                    ),
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }

  void _selectMemberCalendarDate(DateTime date, bool isCurrentMonth) {
    setState(() {
      _memberCalendarSelectedDate = date;
      if (!isCurrentMonth) {
        _memberCalendarMonth = DateTime(date.year, date.month);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final targetContext = _memberCalendarActivitiesKey.currentContext;
      if (targetContext != null) {
        unawaited(
          Scrollable.ensureVisible(
            targetContext,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeInOut,
            alignment: 0.08,
          ),
        );
      }
    });
  }

  Widget _memberItemButton({
    required String key,
    required VoidCallback onPressed,
  }) {
    final adding = _addingMemberItems.contains(key);
    final added = _addedMemberItems.contains(key);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: adding || added ? null : onPressed,
        icon: adding
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(added ? Icons.check : Icons.add),
        label: Text(adding
            ? 'Agregando…'
            : added
                ? 'Agregado a tu horario'
                : 'Agregar a tu horario'),
      ),
    );
  }

  Widget _buildClassHome() => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 32),
            children: [
              Text('Mis clases',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      )),
              const SizedBox(height: 6),
              Text(
                _user == null
                    ? 'Inicia sesión con Google o correo para crear tus clases y sincronizar tus horarios.'
                    : 'Crea una clase y configura su horario, asignaturas y apuntes.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (_user == null)
                      FilledButton.icon(
                        onPressed: _showAccount,
                        icon: const Icon(Icons.login),
                        label: const Text('Iniciar sesión'),
                      )
                    else ...[
                      FilledButton.icon(
                        onPressed: _offlineMode ? null : _createClass,
                        icon: const Icon(Icons.add),
                        label: const Text('Crear clase'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _offlineMode ? null : _joinClass,
                        icon: const Icon(Icons.search),
                        label: const Text('Buscar una clase'),
                      ),
                    ],
                    if (_user == null && _offlineSchedule != null)
                      OutlinedButton.icon(
                        onPressed: () =>
                            setState(() => _showOfflineSchedule = true),
                        icon: const Icon(Icons.visibility_outlined),
                        label: const Text('Ver horario guardado'),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (_user != null) ...[
                _buildProductivityDashboard(),
                const SizedBox(height: 20),
              ],
              if (_classes.isEmpty)
                _EmptyState(
                  icon: Icons.class_outlined,
                  message: _user == null
                      ? 'Inicia sesión para crear y guardar tus clases.'
                      : 'Aún no has creado ninguna clase.',
                )
              else
                for (final classItem in _classes) ...[
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      onTap: () async {
                        setState(() {
                          _selectedClassId = classItem.id;
                          _editingSchedule = false;
                          _tab = 0;
                        });
                        final user = _user;
                        if (user != null) {
                          await _saveOfflineSchedule(classItem, user.id);
                        }
                      },
                      leading: const _TaskDamLogo(size: 42),
                      title: Text(classItem.name,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(classItem.accessCode.isEmpty
                          ? classItem.hasSchedule
                              ? '${classItem.subjects.length} asignaturas'
                              : 'Horario sin crear'
                          : '${classItem.hasSchedule ? '${classItem.subjects.length} asignaturas' : 'Horario sin crear'} · Código ${classItem.accessCode}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Salir de la clase',
                            onPressed: () => _deleteClass(classItem),
                            icon: Icon(
                              Icons.delete_outline,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          ),
        ),
      );

  _ProductivityStats _productivityStats() =>
      _ProductivityStats(_tasks, DateTime.now());

  Widget _buildProductivityDashboard() {
    final stats = _productivityStats();
    final colors = Theme.of(context).colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _showProductivityStatistics = true),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                key: const ValueKey('productivity-dashboard-icon'),
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final height in const [10.0, 17.0, 24.0])
                      Container(
                        width: 5,
                        height: height,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: colors.onPrimaryContainer,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Tu productividad',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${stats.pendingCount} pendientes · ${stats.upcomingCount} próximos 7 días',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox.square(
                dimension: 42,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: stats.completionRate,
                      strokeWidth: 4,
                      backgroundColor: colors.surfaceContainerHighest,
                    ),
                    SizedBox(
                      width: 24,
                      height: 18,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${stats.completionPercentage}%',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProductivityStatistics() {
    final stats = _productivityStats();
    final colors = Theme.of(context).colorScheme;
    final maxTasksInDay = stats.tasksByDay.values.fold<int>(
      0,
      (maximum, count) => count > maximum ? count : maximum,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wideLayout =
            constraints.maxWidth >= 760 && constraints.maxHeight >= 500;
        if (wideLayout) {
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: SizedBox(
                height: constraints.maxHeight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                          children: [
                            _buildProductivityProgressCard(stats,
                                compact: true),
                            const SizedBox(height: 8),
                            _buildStatisticsMetrics(stats, compact: true),
                            const SizedBox(height: 8),
                            Expanded(
                              child: _buildTaskDistributionCard(stats,
                                  compact: true),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 7,
                        child: _buildTasksByDayCard(
                          stats,
                          maxTasksInDay,
                          compact: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              children: [
                Text(
                  'Tu progreso',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Resumen de tareas y exámenes de todas tus clases.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 18),
                _buildProductivityProgressCard(stats),
                const SizedBox(height: 12),
                _buildStatisticsMetrics(stats),
                const SizedBox(height: 12),
                _buildTaskDistributionCard(stats),
                const SizedBox(height: 12),
                _buildTasksByDayCard(stats, maxTasksInDay),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildProductivityProgressCard(
    _ProductivityStats stats, {
    bool compact = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final diameter = compact ? 68.0 : 82.0;
    final strokeWidth = compact ? 7.0 : 8.0;
    return Card(
      child: Padding(
        padding: EdgeInsets.all(compact ? 12 : 18),
        child: Row(
          children: [
            SizedBox.square(
              dimension: diameter,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: stats.completionRate,
                    strokeWidth: strokeWidth,
                    backgroundColor: colors.surfaceContainerHighest,
                  ),
                  SizedBox(
                    width: diameter - strokeWidth * 2 - 10,
                    height: compact ? 22 : 26,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${stats.completionPercentage}%',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: compact ? 12 : 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Progreso total',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${stats.completedCount} de ${stats.totalCount} tareas completadas',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatisticsMetrics(
    _ProductivityStats stats, {
    bool compact = false,
  }) =>
      LayoutBuilder(
        builder: (context, constraints) {
          const columns = 2;
          final spacing = compact ? 8.0 : 10.0;
          final itemWidth =
              (constraints.maxWidth - spacing * (columns - 1)) / columns;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              _statisticsMetric(
                width: itemWidth,
                label: 'Pendientes',
                value: '${stats.pendingCount}',
                icon: Icons.checklist,
                compact: compact,
              ),
              _statisticsMetric(
                width: itemWidth,
                label: 'Próximos 7 días',
                value: '${stats.upcomingCount}',
                icon: Icons.event_outlined,
                compact: compact,
              ),
              _statisticsMetric(
                width: itemWidth,
                label: 'Completadas',
                value: '${stats.completedCount}',
                icon: Icons.task_alt,
                compact: compact,
              ),
              _statisticsMetric(
                width: itemWidth,
                label: 'Exámenes próximos',
                value: '${stats.upcomingExamCount}',
                icon: Icons.school_outlined,
                compact: compact,
              ),
            ],
          );
        },
      );

  Widget _buildTaskDistributionCard(
    _ProductivityStats stats, {
    bool compact = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: EdgeInsets.all(compact ? 14 : 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Estado de las tareas',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            SizedBox(height: compact ? 10 : 14),
            if (stats.totalCount == 0)
              Text(
                'Cuando añadas tareas, aquí verás tu progreso.',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              )
            else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: stats.completionRate,
                  minHeight: compact ? 10 : 12,
                  backgroundColor: colors.surfaceContainerHighest,
                ),
              ),
              SizedBox(height: compact ? 8 : 12),
              Row(
                children: [
                  Expanded(
                    child: _chartLegend(
                      color: colors.primary,
                      label: 'Completadas (${stats.completedCount})',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _chartLegend(
                      color: colors.surfaceContainerHighest,
                      label: 'Pendientes (${stats.pendingCount})',
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTasksByDayCard(
    _ProductivityStats stats,
    int maxTasksInDay, {
    bool compact = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: EdgeInsets.all(compact ? 14 : 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tareas por día · próximos 7 días',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            SizedBox(height: compact ? 8 : 14),
            for (final entry in stats.tasksByDay.entries)
              Padding(
                padding: EdgeInsets.symmetric(vertical: compact ? 3 : 5),
                child: Row(
                  children: [
                    SizedBox(
                      width: 74,
                      child: Text(
                        '${calendarWeekdays[entry.key.weekday - 1].substring(0, 3)} ${DateFormat('dd/MM').format(entry.key)}',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: maxTasksInDay == 0
                              ? 0
                              : entry.value / maxTasksInDay,
                          minHeight: compact ? 8 : 10,
                          backgroundColor: colors.surfaceContainerHighest,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 30,
                      child: Text(
                        '${entry.value}',
                        textAlign: TextAlign.end,
                        style: Theme.of(context)
                            .textTheme
                            .labelMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _statisticsMetric({
    required double width,
    required String label,
    required String value,
    required IconData icon,
    bool compact = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: EdgeInsets.all(compact ? 9 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: colors.primary, size: compact ? 18 : 20),
              SizedBox(height: compact ? 4 : 8),
              Text(
                value,
                style: (compact
                        ? Theme.of(context).textTheme.titleMedium
                        : Theme.of(context).textTheme.titleLarge)
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chartLegend({required Color color, required String label}) => Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ],
      );

  Widget _buildOfflineSchedule() {
    final schedule = _offlineSchedule;
    if (schedule == null || !schedule.hasSchedule) {
      return _buildClassHome();
    }
    if (MediaQuery.sizeOf(context).width >= 1100) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: _buildWeeklySchedule(
          classOverride: schedule,
          readOnly: true,
        ),
      );
    }
    return _buildSchedule(classOverride: schedule, readOnly: true);
  }

  Widget _buildScheduleSetup() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.calendar_month_outlined,
                  size: 42, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 14),
              Text('Aún no hay horario',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              const Text('Crea un horario semanal para esta clase.'),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _createSchedule,
                icon: const Icon(Icons.add),
                label: const Text('Crear horario'),
              ),
            ],
          ),
        ),
      );

  Widget _buildDesktopDashboard() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          children: [
            if (_user != null) ...[
              _buildProductivityDashboard(),
              const SizedBox(height: 12),
            ],
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                      flex: 48,
                      child: _DesktopPanel(
                          child: _buildWeeklySchedule(readOnly: _offlineMode))),
                  const SizedBox(width: 12),
                  Expanded(
                      flex: 26,
                      child: _DesktopPanel(child: _buildTasks(desktop: true))),
                  const SizedBox(width: 12),
                  Expanded(
                      flex: 26,
                      child:
                          _DesktopPanel(child: _buildReminders(desktop: true))),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _buildWeeklySchedule({
    ScheduleClass? classOverride,
    bool readOnly = false,
  }) {
    final classItem = classOverride ?? _selectedClass;
    if (classItem == null) return const SizedBox.shrink();
    if (!classItem.hasSchedule) {
      return readOnly
          ? const _EmptyState(
              icon: Icons.calendar_month_outlined,
              message: 'No hay un horario guardado en este dispositivo.',
            )
          : _buildScheduleSetup();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
          child: readOnly
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ScheduleHeading(name: classItem.name),
                    const SizedBox(height: 4),
                    const Text(
                        'Horario guardado en este dispositivo · Solo lectura'),
                  ],
                )
              : _buildScheduleToolbar(classItem),
        ),
        Expanded(
          child: Column(
            children: [
              Row(
                children: [
                  const SizedBox(width: _desktopTimeColumnWidth),
                  for (final day in weekdays)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Container(
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(day,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Expanded(
                child: Column(
                  children: [
                    for (var row = 0; row < 7; row++)
                      Expanded(
                        child: row == 3
                            ? const _WeeklyBreakRow()
                            : Row(
                                children: [
                                  SizedBox(
                                    width: _desktopTimeColumnWidth,
                                    child: Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Container(
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .surfaceContainerHigh,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          classItem
                                              .times[row < 3 ? row : row - 1],
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall,
                                        ),
                                      ),
                                    ),
                                  ),
                                  for (final day in weekdays)
                                    Expanded(
                                      child: _buildDesktopScheduleCell(
                                        classItem,
                                        day,
                                        row < 3 ? row : row - 1,
                                        readOnly: readOnly,
                                      ),
                                    ),
                                ],
                              ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildScheduleToolbar(ScheduleClass classItem) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ScheduleHeading(name: classItem.name),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (!classItem.isComplete)
                FilledButton.tonalIcon(
                  onPressed: _createSubject,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Crear asignatura'),
                ),
              if (classItem.subjects.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: _editSubjects,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Editar asignaturas'),
                ),
              OutlinedButton.icon(
                onPressed: () =>
                    setState(() => _editingSchedule = !_editingSchedule),
                icon: Icon(_editingSchedule
                    ? Icons.check
                    : Icons.edit_calendar_outlined),
                label: Text(
                    _editingSchedule ? 'Terminar edición' : 'Editar horario'),
              ),
              OutlinedButton.icon(
                onPressed: _editScheduleTimes,
                icon: const Icon(Icons.schedule_outlined, size: 18),
                label: const Text('Editar horas'),
              ),
            ],
          ),
        ],
      );

  Widget _buildDesktopScheduleCell(
    ScheduleClass classItem,
    String day,
    int period, {
    bool readOnly = false,
  }) {
    final subject = classItem.subjectById(classItem.cells['${day}_$period']);
    if (subject == null) {
      return _EmptyScheduleCell(
        key: ValueKey('schedule-cell-$day-$period'),
        onTap: readOnly ? null : () => _assignScheduleCell(day, period),
      );
    }
    return _WeeklyClassCell(
      subject: subject,
      onTap: readOnly ? null : () => _tapScheduleCell(day, period, subject),
      editing: !readOnly && _editingSchedule,
    );
  }

  Widget _buildSchedule({
    ScheduleClass? classOverride,
    bool readOnly = false,
  }) {
    final classItem = classOverride ?? _selectedClass;
    if (classItem == null) return const SizedBox.shrink();
    if (!classItem.hasSchedule) {
      return readOnly
          ? const _EmptyState(
              icon: Icons.calendar_month_outlined,
              message: 'No hay un horario guardado en este dispositivo.',
            )
          : _buildScheduleSetup();
    }
    final day = weekdays[_selectedDay];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        if (readOnly) ...[
          _ScheduleHeading(name: classItem.name),
          const Padding(
            padding: EdgeInsets.only(top: 4, bottom: 12),
            child: Text('Horario guardado en este dispositivo · Solo lectura'),
          ),
        ] else
          _buildScheduleToolbar(classItem),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var index = 0; index < weekdays.length; index++) ...[
                if (index > 0) const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(weekdays[index]),
                  selected: _selectedDay == index,
                  onSelected: (_) => setState(() => _selectedDay = index),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (var period = 0; period < 6; period++) ...[
          if (period == 3) ...[
            const SizedBox(height: 8),
            const _BreakRow(),
            const SizedBox(height: 8),
          ],
          _buildMobileScheduleCell(
            classItem,
            day,
            period,
            readOnly: readOnly,
          ),
          if (period < 5) const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildMobileScheduleCell(
    ScheduleClass classItem,
    String day,
    int period, {
    bool readOnly = false,
  }) {
    final subject = classItem.subjectById(classItem.cells['${day}_$period']);
    if (readOnly) {
      return _ReadOnlyScheduleRow(
        time: classItem.times[period],
        subject: subject,
      );
    }
    if (subject == null) {
      return _EmptyScheduleRow(
        key: ValueKey('schedule-cell-$day-$period'),
        time: classItem.times[period],
        onTap: () => _assignScheduleCell(day, period),
      );
    }
    return _ClassRow(
      time: classItem.times[period],
      subject: subject,
      onTap: () => _tapScheduleCell(day, period, subject),
      editing: _editingSchedule,
    );
  }

  Future<void> _assignScheduleCell(String day, int period) async {
    final classItem = _selectedClass;
    if (classItem == null) return;
    if (classItem.subjects.isEmpty) {
      _showMessage(
          'No hay asignaturas. Crea una antes de rellenar el horario.');
      return;
    }
    final selected = await showModalBottomSheet<ClassSubject>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
              child: Text('Elige asignatura',
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final subject in classItem.subjects)
              ListTile(
                leading:
                    CircleAvatar(backgroundColor: _parseColor(subject.color)),
                title: Text(subject.name),
                subtitle: Text(subject.teacher),
                onTap: () => Navigator.pop(context, subject),
              ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    await _perform(() => _service.setScheduleCell(
          classId: classItem.id,
          day: day,
          period: period,
          subjectId: selected.id,
        ));
  }

  void _tapScheduleCell(String day, int period, ClassSubject subject) {
    if (_editingSchedule) {
      _editScheduleCell(day, period, subject);
    } else {
      _editTask(day: day, subject: subject.name);
    }
  }

  Future<void> _editScheduleCell(
    String day,
    int period,
    ClassSubject subject,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: const Text('Mover a otra hora'),
              onTap: () => Navigator.pop(context, 'move'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Cambiar asignatura'),
              onTap: () => Navigator.pop(context, 'change'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Vaciar casilla'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'change') {
      await _assignScheduleCell(day, period);
    } else if (action == 'delete') {
      final classItem = _selectedClass;
      if (classItem != null) {
        await _perform(() => _service.setScheduleCell(
              classId: classItem.id,
              day: day,
              period: period,
              subjectId: null,
            ));
      }
    } else if (action == 'move') {
      await _moveScheduleCell(day, period, subject);
    }
  }

  Future<void> _moveScheduleCell(
    String fromDay,
    int fromPeriod,
    ClassSubject subject,
  ) async {
    final classItem = _selectedClass;
    if (classItem == null) return;
    final destinationSlots = [
      for (final day in weekdays)
        for (var period = 0; period < 6; period++)
          if (!(day == fromDay && period == fromPeriod)) '${day}_$period',
    ];
    var selectedSlot = destinationSlots.first;
    final destination = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Mover asignatura'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'Si eliges una franja ocupada, las asignaturas intercambiarán su sitio.'),
              const SizedBox(height: 12),
              DropdownButton<String>(
                isExpanded: true,
                value: selectedSlot,
                items: [
                  for (final slot in destinationSlots)
                    DropdownMenuItem(
                      value: slot,
                      child: Text(_slotLabel(classItem, slot)),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setDialogState(() => selectedSlot = value);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selectedSlot),
              child: const Text('Mover'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || destination == null) return;
    final separator = destination.lastIndexOf('_');
    await _perform(() => _service.moveScheduleCell(
          classId: classItem.id,
          fromDay: fromDay,
          fromPeriod: fromPeriod,
          toDay: destination.substring(0, separator),
          toPeriod: int.parse(destination.substring(separator + 1)),
          subjectId: subject.id,
          destinationSubjectId: classItem.cells[destination],
        ));
  }

  String _slotLabel(ScheduleClass classItem, String slot) {
    final separator = slot.lastIndexOf('_');
    final day = slot.substring(0, separator);
    final period = int.parse(slot.substring(separator + 1));
    final target = classItem.subjectById(classItem.cells[slot]);
    return '$day · ${classItem.times[period]} · ${target?.name ?? 'Vacía'}';
  }

  Widget _buildCalendar() {
    if (_user == null) {
      return _SignInPrompt(onSignIn: _showAccount);
    }
    final firstDay = DateTime(_calendarMonth.year, _calendarMonth.month);
    final lastDay = DateTime(_calendarMonth.year, _calendarMonth.month + 1, 0);
    final gridStart = mondayOf(firstDay);
    final visibleDays =
        ((lastDay.difference(gridStart).inDays + 1 + 6) ~/ 7) * 7;
    final monthTasks = _tasks
        .where((task) =>
            _calendarClassFilter == '__all__' ||
            task.scheduleId == _calendarClassFilter)
        .toList();
    final monthlyTaskCount = monthTasks.where((task) {
      final weekdayIndex = calendarWeekdays.indexOf(task.day);
      if (weekdayIndex < 0) return false;
      final taskDate =
          mondayOf(task.weekStart).add(Duration(days: weekdayIndex));
      return !taskDate.isBefore(firstDay) && !taskDate.isAfter(lastDay);
    }).length;
    const monthNames = [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];
    final screenWidth = MediaQuery.sizeOf(context).width;
    final gridWidth = screenWidth;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Mes anterior',
                onPressed: () => _moveCalendarMonth(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '${monthNames[_calendarMonth.month - 1]} ${_calendarMonth.year}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'Mes siguiente',
                onPressed: () => _moveCalendarMonth(1),
                icon: const Icon(Icons.chevron_right),
              ),
              const SizedBox(width: 4),
              OutlinedButton(
                onPressed: () {
                  final now = DateTime.now();
                  setState(() {
                    _calendarMonth = DateTime(now.year, now.month);
                    _calendarSelectedDate =
                        DateTime(now.year, now.month, now.day);
                  });
                },
                child: const Text('Hoy'),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Añadir tarea',
                onPressed: _addCalendarTask,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _calendarClassFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Clase',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: '__all__',
                      child: Text('Todas las clases'),
                    ),
                    for (final classItem in _classes)
                      DropdownMenuItem<String>(
                        value: classItem.id,
                        child: Text(classItem.name,
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _calendarClassFilter = value);
                    }
                  },
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '$monthlyTaskCount ${monthlyTaskCount == 1 ? 'tarea' : 'tareas'}',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: gridWidth,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        for (final day in const [
                          'LUN',
                          'MAR',
                          'MIÉ',
                          'JUE',
                          'VIE',
                          'SÁB',
                          'DOM'
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                day,
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      fontWeight: FontWeight.w800,
                                    ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final rows = visibleDays ~/ 7;
                        final cellHeight = (constraints.maxHeight - 8) / rows;
                        final compactCell = cellHeight < 96;
                        return GridView.builder(
                          key: const ValueKey('calendar-month-grid'),
                          padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 7,
                            mainAxisExtent: cellHeight,
                          ),
                          itemCount: visibleDays,
                          itemBuilder: (context, index) {
                            final date = gridStart.add(Duration(days: index));
                            final isCurrentMonth =
                                date.month == _calendarMonth.month;
                            final isSelected =
                                dateKey(date) == dateKey(_calendarSelectedDate);
                            final isToday =
                                dateKey(date) == dateKey(DateTime.now());
                            final maxByWidth = gridWidth < 700 ? 1 : 2;
                            final tasks = monthTasks.where((task) {
                              final weekdayIndex =
                                  calendarWeekdays.indexOf(task.day);
                              if (weekdayIndex < 0) return false;
                              final taskDate = mondayOf(task.weekStart)
                                  .add(Duration(days: weekdayIndex));
                              return dateKey(taskDate) == dateKey(date);
                            }).toList();
                            final headerHeight = compactCell ? 35.0 : 44.0;
                            final taskExtent = compactCell ? 24.0 : 26.0;
                            final moreExtent = compactCell ? 17.0 : 20.0;
                            final availableWithoutMore =
                                (cellHeight - headerHeight)
                                    .clamp(0.0, double.infinity);
                            final availableWithMore =
                                (cellHeight - headerHeight - moreExtent)
                                    .clamp(0.0, double.infinity);
                            final fitWithoutMore =
                                (availableWithoutMore / taskExtent).floor();
                            final fitWithMore =
                                (availableWithMore / taskExtent).floor();
                            final visibleTaskCount =
                                tasks.length <= fitWithoutMore
                                    ? maxByWidth
                                    : fitWithMore.clamp(0, maxByWidth);
                            return DragTarget<TaskItem>(
                              key: ValueKey(
                                  'calendar-drop-date-${dateKey(date)}'),
                              onAcceptWithDetails: (details) => unawaited(
                                  _moveCalendarTask(details.data, date)),
                              builder: (context, candidates, rejected) {
                                final isDropTarget = candidates.isNotEmpty;
                                return Card(
                                  key: ValueKey(
                                      'calendar-date-${dateKey(date)}'),
                                  margin: const EdgeInsets.all(2),
                                  clipBehavior: Clip.antiAlias,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(6),
                                    side: BorderSide(
                                      color: isDropTarget
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
                                          : isSelected
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                              : Theme.of(context)
                                                  .colorScheme
                                                  .outlineVariant,
                                      width:
                                          isDropTarget || isSelected ? 2 : 0.6,
                                    ),
                                  ),
                                  color: isDropTarget
                                      ? Theme.of(context)
                                          .colorScheme
                                          .primaryContainer
                                      : isCurrentMonth
                                          ? Theme.of(context)
                                              .colorScheme
                                              .surfaceContainerLow
                                          : Theme.of(context)
                                              .colorScheme
                                              .surfaceContainerLowest,
                                  child: InkWell(
                                    onTap: () {
                                      setState(
                                          () => _calendarSelectedDate = date);
                                      unawaited(
                                          _showCalendarDayTasks(date, tasks));
                                    },
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: compactCell ? 3 : 5,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Align(
                                            alignment: Alignment.centerLeft,
                                            child: Container(
                                              width: compactCell ? 22 : 26,
                                              height: compactCell ? 22 : 26,
                                              alignment: Alignment.center,
                                              decoration: isToday
                                                  ? BoxDecoration(
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .primary,
                                                      shape: BoxShape.circle,
                                                    )
                                                  : null,
                                              child: Text(
                                                '${date.day}',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelMedium
                                                    ?.copyWith(
                                                      color: !isCurrentMonth
                                                          ? Theme.of(context)
                                                              .colorScheme
                                                              .onSurfaceVariant
                                                          : isToday
                                                              ? Theme.of(
                                                                      context)
                                                                  .colorScheme
                                                                  .onPrimary
                                                              : null,
                                                      fontWeight:
                                                          isToday || isSelected
                                                              ? FontWeight.w800
                                                              : FontWeight.w500,
                                                    ),
                                              ),
                                            ),
                                          ),
                                          SizedBox(height: compactCell ? 1 : 2),
                                          for (final task
                                              in tasks.take(visibleTaskCount))
                                            Padding(
                                              padding: EdgeInsets.only(
                                                  bottom: compactCell ? 2 : 3),
                                              child: _CalendarMonthTask(
                                                task: task,
                                                draggable: true,
                                                isDragging:
                                                    _draggingCalendarTaskId ==
                                                        task.id,
                                                onDragStarted: () => setState(
                                                    () =>
                                                        _draggingCalendarTaskId =
                                                            task.id),
                                                onDragEnd: (_) => setState(() =>
                                                    _draggingCalendarTaskId =
                                                        null),
                                                onTap: () => _editTask(
                                                  day: task.day,
                                                  subject: task.subject,
                                                  task: task,
                                                ),
                                              ),
                                            ),
                                          if (tasks.length > visibleTaskCount)
                                            Align(
                                              alignment: Alignment.centerLeft,
                                              child: TextButton(
                                                key: ValueKey(
                                                    'calendar-more-${dateKey(date)}'),
                                                onPressed: () {
                                                  setState(() =>
                                                      _calendarSelectedDate =
                                                          date);
                                                  _showCalendarDayTasks(
                                                      date, tasks);
                                                },
                                                style: TextButton.styleFrom(
                                                  minimumSize: Size.zero,
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 2,
                                                      vertical: 1),
                                                  tapTargetSize:
                                                      MaterialTapTargetSize
                                                          .shrinkWrap,
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                ),
                                                child: Text(
                                                  '+${tasks.length - visibleTaskCount} más',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .primary,
                                                      ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _moveCalendarMonth(int offset) {
    setState(() {
      _calendarMonth =
          DateTime(_calendarMonth.year, _calendarMonth.month + offset);
      _calendarSelectedDate =
          DateTime(_calendarMonth.year, _calendarMonth.month);
    });
  }

  Future<void> _moveCalendarTask(TaskItem task, DateTime targetDate) async {
    final day = calendarWeekdays[targetDate.weekday - 1];
    final weekStart = mondayOf(targetDate);
    if (task.day == day &&
        dateKey(mondayOf(task.weekStart)) == dateKey(weekStart)) {
      return;
    }
    if (_user == null) {
      _showMessage('Inicia sesión para mover tareas.');
      return;
    }

    try {
      await _service.saveTask(
        id: task.id,
        day: day,
        subject: task.subject,
        message: task.message,
        color: task.color,
        weekStart: weekStart,
        isExam: task.isExam,
        scheduleId: task.scheduleId,
      );
      if (!mounted) return;
      setState(() => _draggingCalendarTaskId = null);
      await _loadData();
      if (!mounted) return;
      if (_calendarService.isConnected &&
          !await _service.hasPendingOfflineMutation('tasks', task.id)) {
        final movedTask = TaskItem(
          id: task.id,
          day: day,
          subject: task.subject,
          message: task.message,
          color: task.color,
          weekStart: weekStart,
          isExam: task.isExam,
          completed: task.completed,
          scheduleId: task.scheduleId,
          createdAt: task.createdAt,
        );
        try {
          await _calendarService.moveTask(movedTask);
          if (!mounted) return;
          _showMessage('Tarea movida al $day.');
        } catch (error) {
          if (!mounted) return;
          _showMessage(
              'La tarea se movió, pero Google Calendar no se actualizó: $error');
        }
      } else {
        _showMessage(
          'Tarea movida al $day. Conecta Google Calendar desde Ajustes para sincronizarla.',
        );
      }
    } catch (error) {
      _showMessage('No se pudo mover la tarea: $error');
    } finally {
      if (mounted) setState(() => _draggingCalendarTaskId = null);
    }
  }

  Future<void> _showCalendarDayTasks(
      DateTime date, List<TaskItem> tasks) async {
    final dayTasks = List<TaskItem>.of(tasks);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.75,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${calendarWeekdays[date.weekday - 1]} · ${DateFormat('dd/MM/yyyy').format(date)}',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                if (dayTasks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: Text(
                      'No hay tareas para este día.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                      itemCount: dayTasks.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final task = dayTasks[index];
                        return _CalendarMonthTask(
                          task: task,
                          onTap: () {
                            Navigator.pop(context);
                            _editTask(
                              day: task.day,
                              subject: task.subject,
                              task: task,
                            );
                          },
                          onToggle: (completed) => unawaited(
                            _perform(
                              () => _service.setTaskCompleted(
                                task.id,
                                completed,
                              ),
                              onSuccess: () {
                                if (!context.mounted) return;
                                final taskIndex = dayTasks.indexWhere(
                                    (item) => item.id == task.id);
                                if (taskIndex < 0) return;
                                setSheetState(() {
                                  dayTasks[taskIndex] = TaskItem(
                                    id: task.id,
                                    day: task.day,
                                    subject: task.subject,
                                    message: task.message,
                                    color: task.color,
                                    weekStart: task.weekStart,
                                    isExam: task.isExam,
                                    completed: completed,
                                    scheduleId: task.scheduleId,
                                    createdAt: task.createdAt,
                                  );
                                });
                              },
                            ),
                          ),
                          onDelete: () {
                            Navigator.pop(context);
                            unawaited(_deleteTask(task));
                          },
                          expanded: true,
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTasks({bool desktop = false}) {
    if (_user == null) {
      return desktop
          ? _DesktopSignInPrompt(
              title: 'Tareas y exámenes', onSignIn: _showAccount)
          : _SignInPrompt(onSignIn: _showAccount);
    }
    final classItem = _selectedClass;
    final visible = tasksByDateProximity(_tasks.where((task) =>
        (classItem == null ||
            task.scheduleId == null ||
            task.scheduleId == classItem.id) &&
        task.completed == _showTaskHistory));
    return Column(
      children: [
        _SectionHeader(
          title: _showTaskHistory ? 'Historial de tareas' : 'Pendientes',
          actionLabel: _showTaskHistory ? 'Ver pendientes' : 'Historial',
          compact: desktop,
          onAdd: desktop && classItem != null && classItem.subjects.isNotEmpty
              ? () => _editTask(
                    day: weekdays[_selectedDay],
                    subject: classItem.subjects.first.name,
                  )
              : null,
          onAction: () => setState(() => _showTaskHistory = !_showTaskHistory),
        ),
        Expanded(
          child: visible.isEmpty
              ? _EmptyState(
                  icon: Icons.checklist,
                  message: _showTaskHistory
                      ? 'Todavía no hay tareas completadas.'
                      : 'Tus tareas y exámenes aparecerán aquí.',
                )
              : RefreshIndicator(
                  onRefresh: _loadData,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final task = visible[index];
                      return _TaskCard(
                        task: task,
                        onToggle: (completed) => _perform(
                          () => _service.setTaskCompleted(task.id, completed),
                        ),
                        onEdit: () => _editTask(
                          day: task.day,
                          subject: task.subject,
                          task: task,
                        ),
                        onDelete: () => _deleteTask(task),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildReminders({bool desktop = false}) {
    if (_user == null) {
      return desktop
          ? _DesktopSignInPrompt(title: 'Recordatorios', onSignIn: _showAccount)
          : _SignInPrompt(onSignIn: _showAccount);
    }
    final visible = _reminders
        .where((reminder) => reminder.completed == _showReminderHistory)
        .toList();
    return Column(
      children: [
        _SectionHeader(
          title: _showReminderHistory
              ? 'Recordatorios completados'
              : 'Por recordar',
          actionLabel: _showReminderHistory ? 'Ver pendientes' : 'Historial',
          compact: desktop,
          onAdd: desktop ? () => _editReminder() : null,
          onAction: () =>
              setState(() => _showReminderHistory = !_showReminderHistory),
        ),
        Expanded(
          child: visible.isEmpty
              ? _EmptyState(
                  icon: Icons.bookmark_border,
                  message: _showReminderHistory
                      ? 'Todavía no hay recordatorios completados.'
                      : 'Guarda aquí temas o apuntes sin fecha.',
                )
              : RefreshIndicator(
                  onRefresh: _loadData,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final reminder = visible[index];
                      return _ReminderCard(
                        reminder: reminder,
                        onToggle: (completed) => _perform(
                          () => _service.setReminderCompleted(
                              reminder.id, completed),
                        ),
                        onEdit: () => _editReminder(reminder: reminder),
                        onDelete: () => _deleteReminder(reminder),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

String _colorHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).substring(2)}';

class _PasswordUpdateDialog extends StatefulWidget {
  const _PasswordUpdateDialog({required this.client});

  final SupabaseClient client;

  @override
  State<_PasswordUpdateDialog> createState() => _PasswordUpdateDialogState();
}

class _PasswordUpdateDialogState extends State<_PasswordUpdateDialog> {
  final _passwordController = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final password = _passwordController.text;
    if (password.length < 6) {
      setState(
          () => _error = 'La contraseña debe tener al menos 6 caracteres.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.auth.updateUser(UserAttributes(password: password));
      if (mounted) Navigator.pop(context);
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Crear contraseña nueva'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Nueva contraseña'),
              onSubmitted: (_) => _saving ? null : _save(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Ahora no'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Guardar contraseña'),
          ),
        ],
      );
}

class _TaskDamLogo extends StatelessWidget {
  const _TaskDamLogo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Image.asset(
          'icons/icon-192.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
}

class _ScheduleHeading extends StatelessWidget {
  const _ScheduleHeading({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 22,
              height: 3,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '2º DAM  ·  HORARIO',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          name,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
        ),
        const SizedBox(height: 5),
        Text(
          'Selecciona una casilla vacía para añadir una asignatura.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.35,
              ),
        ),
      ],
    );
  }
}

class _DesktopPanel extends StatelessWidget {
  const _DesktopPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: child,
      );
}

class _EmptyScheduleCell extends StatelessWidget {
  const _EmptyScheduleCell({super.key, required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(3),
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(6),
          child: onTap == null
              ? const SizedBox.expand()
              : InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: onTap,
                  child: Center(
                    child: Icon(Icons.add,
                        color: Theme.of(context).colorScheme.primary),
                  ),
                ),
        ),
      );
}

class _EmptyScheduleRow extends StatelessWidget {
  const _EmptyScheduleRow({super.key, required this.time, required this.onTap});

  final String time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 105,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(time,
                        style: Theme.of(context).textTheme.labelMedium),
                  ),
                ),
                Expanded(
                  child: Icon(Icons.add,
                      color: Theme.of(context).colorScheme.primary),
                ),
              ],
            ),
          ),
        ),
      );
}

class _ReadOnlyScheduleRow extends StatelessWidget {
  const _ReadOnlyScheduleRow({required this.time, required this.subject});

  final String time;
  final ClassSubject? subject;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 100,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(time,
                      style: Theme.of(context).textTheme.labelMedium),
                ),
              ),
              Container(
                width: 5,
                height: 34,
                color: subject == null
                    ? Theme.of(context).colorScheme.surfaceContainerHighest
                    : _parseColor(subject!.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subject?.name ?? 'Libre',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (subject != null) Text(subject!.teacher),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class _WeeklyClassCell extends StatefulWidget {
  const _WeeklyClassCell({
    required this.subject,
    required this.onTap,
    required this.editing,
  });

  final ClassSubject subject;
  final VoidCallback? onTap;
  final bool editing;

  @override
  State<_WeeklyClassCell> createState() => _WeeklyClassCellState();
}

class _WeeklyClassCellState extends State<_WeeklyClassCell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = _parseColor(widget.subject.color);
    final radius = BorderRadius.circular(6);
    return Padding(
      padding: const EdgeInsets.all(3),
      child: MouseRegion(
        cursor: widget.onTap == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          transform: Matrix4.diagonal3Values(
              _hovered ? 1.04 : 1.0, _hovered ? 1.04 : 1.0, 1.0),
          transformAlignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: widget.editing
                ? Border.all(color: Colors.white70, width: 1.5)
                : null,
            boxShadow: _hovered
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.5),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : null,
          ),
          child: Material(
            color: color,
            borderRadius: radius,
            child: InkWell(
              borderRadius: radius,
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      widget.subject.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .labelLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      widget.subject.teacher,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(fontSize: 9),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WeeklyBreakRow extends StatelessWidget {
  const _WeeklyBreakRow();

  @override
  Widget build(BuildContext context) => Row(
        children: [
          const SizedBox(
            width: _desktopTimeColumnWidth,
            child: Padding(
              padding: EdgeInsets.all(3),
              child: Text('11:15 - 11:45', textAlign: TextAlign.center),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'RECREO',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800, letterSpacing: 1.2),
                ),
              ),
            ),
          ),
        ],
      );
}

class _ClassRow extends StatelessWidget {
  const _ClassRow({
    required this.time,
    required this.subject,
    required this.onTap,
    required this.editing,
  });

  final String time;
  final ClassSubject subject;
  final VoidCallback onTap;
  final bool editing;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              children: [
                Container(width: 5, color: _parseColor(subject.color)),
                SizedBox(
                  width: 100,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(time,
                        style: Theme.of(context).textTheme.labelMedium),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(subject.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        Text('Prof. ${subject.teacher}',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant)),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Icon(
                    editing ? Icons.edit_outlined : Icons.add_circle_outline,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _BreakRow extends StatelessWidget {
  const _BreakRow();

  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 11, horizontal: 16),
          child: Row(
            children: [
              SizedBox(width: 100, child: Text('11:15 - 11:45')),
              Icon(Icons.coffee_outlined, size: 18),
              SizedBox(width: 8),
              Text('RECREO',
                  style: TextStyle(
                      fontWeight: FontWeight.w800, letterSpacing: 1.2)),
            ],
          ),
        ),
      );
}

class _SignInPrompt extends StatelessWidget {
  const _SignInPrompt({required this.onSignIn});

  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline,
                  size: 40, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 14),
              Text('Tus apuntes, solo para ti',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                  'Inicia sesión para sincronizar tareas y recordatorios con tu cuenta.'),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onSignIn,
                icon: const Icon(Icons.login),
                label: const Text('Iniciar sesión'),
              ),
            ],
          ),
        ),
      );
}

class _DesktopSignInPrompt extends StatelessWidget {
  const _DesktopSignInPrompt({required this.title, required this.onSignIn});

  final String title;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Icon(Icons.lock_outline,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              const Text('Inicia sesión para consultar y guardar tus apuntes.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onSignIn,
                icon: const Icon(Icons.login),
                label: const Text('Iniciar sesión'),
              ),
            ],
          ),
        ),
      );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.actionLabel,
    required this.onAction,
    this.onAdd,
    this.compact = false,
  });

  final String title;
  final String actionLabel;
  final VoidCallback onAction;
  final VoidCallback? onAdd;
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
        child: Row(
          children: [
            Expanded(
                child: Text(title,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700))),
            if (onAdd != null)
              IconButton(
                tooltip: 'Añadir',
                onPressed: onAdd,
                icon: const Icon(Icons.add),
              ),
            if (compact)
              IconButton(
                tooltip: actionLabel,
                onPressed: onAction,
                icon: const Icon(Icons.history),
              )
            else
              TextButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      );
}

class _CalendarMonthTask extends StatelessWidget {
  const _CalendarMonthTask({
    required this.task,
    required this.onTap,
    this.expanded = false,
    this.onDelete,
    this.onToggle,
    this.draggable = false,
    this.isDragging = false,
    this.onDragStarted,
    this.onDragEnd,
  });

  final TaskItem task;
  final VoidCallback onTap;
  final bool expanded;
  final VoidCallback? onDelete;
  final ValueChanged<bool>? onToggle;
  final bool draggable;
  final bool isDragging;
  final VoidCallback? onDragStarted;
  final ValueChanged<DraggableDetails>? onDragEnd;

  @override
  Widget build(BuildContext context) {
    final color = _parseColor(task.color);
    if (expanded) {
      return Card(
        key: ValueKey('calendar-day-task-${task.id}'),
        color: color.withValues(alpha: 0.18),
        child: ListTile(
          leading: Icon(
            task.isExam ? Icons.school_outlined : Icons.checklist,
            color: color,
          ),
          title: Text(task.subject),
          subtitle: Text(task.message),
          trailing: onToggle == null && onDelete == null
              ? task.completed
                  ? const Icon(Icons.check_circle_outline)
                  : null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onToggle != null)
                      IconButton(
                        key: ValueKey('calendar-day-task-toggle-${task.id}'),
                        tooltip: task.completed
                            ? 'Marcar como pendiente'
                            : 'Marcar como completada',
                        onPressed: () => onToggle!(!task.completed),
                        icon: SizedBox(
                          key: ValueKey(
                            'calendar-day-task-status-${task.id}-${task.completed ? 'completed' : 'pending'}',
                          ),
                          width: 20,
                          height: 20,
                          child: CustomPaint(
                            painter: _CalendarTaskStatusPainter(
                              completed: task.completed,
                              color: task.completed
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context).colorScheme.onSurface,
                              checkColor:
                                  Theme.of(context).colorScheme.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    if (onDelete != null)
                      IconButton(
                        key: ValueKey('calendar-day-task-delete-${task.id}'),
                        tooltip: 'Eliminar tarea',
                        onPressed: onDelete,
                        icon: const Icon(Icons.delete_outline),
                      ),
                  ],
                ),
          onTap: onTap,
        ),
      );
    }
    Widget tile() => Material(
          color: color.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(5),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(5),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
              child: Row(
                children: [
                  if (task.isExam)
                    const Padding(
                      padding: EdgeInsets.only(right: 3),
                      child: Icon(Icons.school_outlined, size: 12),
                    ),
                  Expanded(
                    child: Text(
                      '${task.subject}: ${task.message}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Colors.black87,
                            fontWeight: FontWeight.w600,
                            decoration: task.completed
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    if (!draggable) return tile();
    return Draggable<TaskItem>(
      key: ValueKey('calendar-drag-${task.id}'),
      data: task,
      onDragStarted: onDragStarted,
      onDragEnd: onDragEnd,
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(width: 190, child: tile()),
      ),
      childWhenDragging: Opacity(opacity: 0.25, child: tile()),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: isDragging ? 0.25 : 1,
        child: tile(),
      ),
    );
  }
}

class _CalendarTaskStatusPainter extends CustomPainter {
  const _CalendarTaskStatusPainter({
    required this.completed,
    required this.color,
    required this.checkColor,
  });

  final bool completed;
  final Color color;
  final Color checkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    if (!completed) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          bounds.deflate(2),
          const Radius.circular(4),
        ),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      return;
    }

    canvas.drawCircle(
      bounds.center,
      size.shortestSide / 2,
      Paint()..color = color,
    );
    final check = Path()
      ..moveTo(size.width * 0.27, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.68)
      ..lineTo(size.width * 0.75, size.height * 0.34);
    canvas.drawPath(
      check,
      Paint()
        ..color = checkColor
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_CalendarTaskStatusPainter oldDelegate) =>
      completed != oldDelegate.completed ||
      color != oldDelegate.color ||
      checkColor != oldDelegate.checkColor;
}

class _TaskCard extends StatelessWidget {
  const _TaskCard(
      {required this.task,
      required this.onToggle,
      required this.onEdit,
      required this.onDelete});

  final TaskItem task;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final weekEnd = task.weekStart.add(const Duration(days: 6));
    final weekText =
        '${DateFormat('dd/MM').format(task.weekStart)} - ${DateFormat('dd/MM').format(weekEnd)}';
    return _AccentCard(
      color: _parseColor(task.color),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('${task.day} · ${task.subject}',
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      if (task.isExam) const _ExamTag(),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: task.completed
                      ? 'Reabrir tarea'
                      : 'Marcar como completada',
                  onPressed: () => onToggle(!task.completed),
                  icon: Icon(
                      task.completed ? Icons.undo : Icons.check_circle_outline),
                ),
                IconButton(
                    tooltip: 'Editar',
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined)),
                IconButton(
                    tooltip: 'Eliminar',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 2, right: 8),
              child: Text(task.message,
                  style: Theme.of(context).textTheme.bodyMedium),
            ),
            const SizedBox(height: 7),
            Text('Semana $weekText',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard(
      {required this.reminder,
      required this.onToggle,
      required this.onEdit,
      required this.onDelete});

  final ReminderItem reminder;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => _AccentCard(
        color: subjectColors[reminder.subject] ??
            Theme.of(context).colorScheme.primary,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                      child: Text(reminder.subject,
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(fontWeight: FontWeight.w700))),
                  IconButton(
                      tooltip: reminder.completed
                          ? 'Reabrir recordatorio'
                          : 'Marcar como completado',
                      onPressed: () => onToggle(!reminder.completed),
                      icon: Icon(reminder.completed
                          ? Icons.undo
                          : Icons.check_circle_outline)),
                  IconButton(
                      tooltip: 'Editar',
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined)),
                  IconButton(
                      tooltip: 'Eliminar',
                      onPressed: onDelete,
                      icon: const Icon(Icons.delete_outline)),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 2, right: 8),
                child: Text(reminder.message),
              ),
            ],
          ),
        ),
      );
}

class _AccentCard extends StatelessWidget {
  const _AccentCard({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            children: [
              Container(width: 5, color: color),
              Expanded(child: child),
            ],
          ),
        ),
      );
}

class _ExamTag extends StatelessWidget {
  const _ExamTag();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFF9E5638),
          borderRadius: BorderRadius.circular(4),
        ),
        child: const Text('EXAMEN',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
      );
}

class _ProductivityStats {
  _ProductivityStats(Iterable<TaskItem> tasks, DateTime now)
      : allTasks = tasks.toList(growable: false),
        today = DateTime(now.year, now.month, now.day) {
    pendingTasks = allTasks.where((task) => !task.completed).toList();
    completedCount = allTasks.length - pendingTasks.length;
    final lastDay = today.add(const Duration(days: 6));
    upcomingTasks = tasksByDateProximity(
      pendingTasks.where((task) {
        final dueDate = taskDueDate(task);
        return !dueDate.isBefore(today) && !dueDate.isAfter(lastDay);
      }),
      referenceDate: today,
    );
    tasksByDay = Map.unmodifiable({
      for (var offset = 0; offset < 7; offset++)
        today.add(Duration(days: offset)): upcomingTasks
            .where((task) =>
                taskDueDate(task) == today.add(Duration(days: offset)))
            .length,
    });
  }

  final List<TaskItem> allTasks;
  final DateTime today;
  late final List<TaskItem> pendingTasks;
  late final List<TaskItem> upcomingTasks;
  late final int completedCount;
  late final Map<DateTime, int> tasksByDay;

  int get totalCount => allTasks.length;
  int get pendingCount => pendingTasks.length;
  int get upcomingCount => upcomingTasks.length;
  int get upcomingExamCount =>
      upcomingTasks.where((task) => task.isExam).length;
  double get completionRate =>
      totalCount == 0 ? 0 : completedCount / totalCount;
  int get completionPercentage => (completionRate * 100).round();
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 38,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text(message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge),
            ],
          ),
        ),
      );
}

Color _parseColor(String value) {
  if (value.startsWith('#') && value.length == 7) {
    return Color(int.parse(value.substring(1), radix: 16) | 0xFF000000);
  }
  final match = RegExp(r'rgb\((\d+),\s*(\d+),\s*(\d+)\)').firstMatch(value);
  if (match != null) {
    final red = int.parse(match.group(1)!);
    final green = int.parse(match.group(2)!);
    final blue = int.parse(match.group(3)!);
    return Color(0xFF000000 | (red << 16) | (green << 8) | blue);
  }
  return const Color(0xFF2787A0);
}
