import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:file_picker/file_picker.dart';

import '../data/schedule.dart';
import '../models/schedule_class.dart';
import '../models/task.dart';

class ClassDraft {
  const ClassDraft(this.name, {this.scheduleTemplateId, this.accessCode});

  final String name;
  final String? scheduleTemplateId;
  final String? accessCode;
}

class ClassEditorSheet extends StatefulWidget {
  const ClassEditorSheet({
    super.key,
    this.initialName,
    this.scheduleTemplates = const [],
  });

  final String? initialName;
  final List<ScheduleClass> scheduleTemplates;

  @override
  State<ClassEditorSheet> createState() => _ClassEditorSheetState();
}

class _ClassEditorSheetState extends State<ClassEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _codeController;
  String? _scheduleTemplateId;

  bool get _isEditing => widget.initialName != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName ?? '');
    _codeController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      ClassDraft(
        _nameController.text.trim(),
        scheduleTemplateId: _scheduleTemplateId,
        accessCode: _codeController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  22, 12, 22, 24 + MediaQuery.viewInsetsOf(context).bottom),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_isEditing ? 'Editar nombre de clase' : 'Crear clase',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 18),
                    TextFormField(
                      controller: _nameController,
                      autofocus: true,
                      maxLength: 100,
                      decoration: const InputDecoration(
                        labelText: 'Nombre de la clase',
                        hintText: 'Por ejemplo, 2º DAM',
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'Escribe un nombre.'
                              : null,
                    ),
                    if (!_isEditing) ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _codeController,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 12,
                        decoration: const InputDecoration(
                          labelText: 'Código de acceso',
                          hintText: 'Por ejemplo, DAM2026',
                          helperText: 'Elige de 6 a 12 letras o números.',
                        ),
                        validator: (value) => value == null ||
                                !RegExp(r'^[A-Za-z0-9]{6,12}$')
                                    .hasMatch(value.trim())
                            ? 'Usa entre 6 y 12 letras o números.'
                            : null,
                      ),
                    ],
                    if (!_isEditing && widget.scheduleTemplates.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _scheduleTemplateId ?? '',
                        decoration: const InputDecoration(
                          labelText: 'Horario',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Crear desde cero'),
                          ),
                          for (final schedule in widget.scheduleTemplates)
                            DropdownMenuItem(
                              value: schedule.id,
                              child: Text(schedule.name),
                            ),
                        ],
                        onChanged: (value) => setState(
                          () => _scheduleTemplateId =
                              value?.isEmpty == true ? null : value,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _save,
                        icon:
                            Icon(_isEditing ? Icons.save_outlined : Icons.add),
                        label:
                            Text(_isEditing ? 'Guardar nombre' : 'Crear clase'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class AccessCodeSheet extends StatefulWidget {
  const AccessCodeSheet({super.key});

  @override
  State<AccessCodeSheet> createState() => _AccessCodeSheetState();
}

class _AccessCodeSheetState extends State<AccessCodeSheet> {
  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, _codeController.text.trim());
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              22, 12, 22, 24 + MediaQuery.viewInsetsOf(context).bottom),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Buscar una clase',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _codeController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 12,
                  decoration: const InputDecoration(
                    labelText: 'Código de acceso',
                  ),
                  validator: (value) => value == null ||
                          !RegExp(r'^[A-Za-z0-9]{6,12}$').hasMatch(value.trim())
                      ? 'Escribe un código válido de 6 a 12 caracteres.'
                      : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _submit,
                    icon: const Icon(Icons.search),
                    label: const Text('Buscar clase'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class SubjectDraft {
  const SubjectDraft({
    required this.name,
    required this.teacher,
    required this.color,
  });

  final String name;
  final String teacher;
  final Color color;
}

class SubjectEditorSheet extends StatefulWidget {
  const SubjectEditorSheet({super.key, this.subject});

  final ClassSubject? subject;

  @override
  State<SubjectEditorSheet> createState() => _SubjectEditorSheetState();
}

class _SubjectEditorSheetState extends State<SubjectEditorSheet> {
  static const _colors = [
    Color(0xFF2787A0),
    Color(0xFF2D8A62),
    Color(0xFFAD623C),
    Color(0xFF7059A5),
    Color(0xFFB28A23),
    Color(0xFF3C687D),
    Color(0xFFAA4961),
    Color(0xFF59666A),
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _teacherController;
  Color _color = _colors.first;

  @override
  void initState() {
    super.initState();
    final subject = widget.subject;
    _nameController = TextEditingController(text: subject?.name ?? '');
    _teacherController = TextEditingController(text: subject?.teacher ?? '');
    if (subject != null) {
      _color = _parseSubjectColor(subject.color) ?? _colors.first;
    }
  }

  Color? _parseSubjectColor(String value) {
    final normalized = value.replaceFirst('#', '');
    final parsed = int.tryParse(normalized, radix: 16);
    if (parsed == null) return null;
    return Color(normalized.length == 6 ? 0xFF000000 | parsed : parsed);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _teacherController.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      SubjectDraft(
        name: _nameController.text.trim(),
        teacher: _teacherController.text.trim(),
        color: _color,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      widget.subject == null
                          ? 'Crear asignatura'
                          : 'Editar asignatura',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: _nameController,
                    autofocus: widget.subject == null,
                    maxLength: 60,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Escribe un nombre.'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _teacherController,
                    maxLength: 60,
                    decoration: const InputDecoration(labelText: 'Profesor'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Escribe el nombre del profesor.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Text('Color', style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final color in _colors)
                        InkWell(
                          key: ValueKey(
                              'subject-color-${color.toARGB32().toRadixString(16)}'),
                          onTap: () => setState(() => _color = color),
                          customBorder: const CircleBorder(),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _color == color
                                    ? Colors.white
                                    : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                        ),
                      if (!_colors.contains(_color))
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: _color,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _save,
                      icon: Icon(widget.subject == null
                          ? Icons.add
                          : Icons.save_outlined),
                      label: Text(widget.subject == null
                          ? 'Añadir asignatura'
                          : 'Guardar cambios'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class ScheduleTimesEditorSheet extends StatefulWidget {
  const ScheduleTimesEditorSheet({super.key, required this.initialTimes});

  final List<String> initialTimes;

  @override
  State<ScheduleTimesEditorSheet> createState() =>
      _ScheduleTimesEditorSheetState();
}

class _ScheduleTimesEditorSheetState extends State<ScheduleTimesEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final List<TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = widget.initialTimes
        .expand((time) => time.split(' - '))
        .map((time) => TextEditingController(text: time))
        .toList();
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _minutes(String value) {
    if (!RegExp(r'^\d{1,2}:\d{2}$').hasMatch(value)) return null;
    final parts = value.split(':');
    final hour = int.parse(parts[0]);
    final minute = int.parse(parts[1]);
    if (hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }

  String? _validateTime(String? value) =>
      _minutes(value ?? '') == null ? 'Usa el formato H:mm o HH:mm.' : null;

  String _formatTime(String value) {
    final parts = value.split(':');
    return '${parts[0].padLeft(2, '0')}:${parts[1]}';
  }

  String? _validateEnd(int startIndex, String? value) {
    final formatError = _validateTime(value);
    if (formatError != null) return formatError;
    final start = _minutes(_controllers[startIndex].text);
    final end = _minutes(value!);
    if (start != null && end! <= start) {
      return 'Debe ser posterior al inicio.';
    }
    return null;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      List.generate(
        _controllers.length ~/ 2,
        (index) => '${_formatTime(_controllers[index * 2].text)} - '
            '${_formatTime(_controllers[index * 2 + 1].text)}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Editar horas del horario',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 16),
                  for (var index = 0; index < _controllers.length; index += 2)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _controllers[index],
                              keyboardType: TextInputType.datetime,
                              decoration: InputDecoration(
                                labelText: 'Hora de inicio · ${index ~/ 2 + 1}',
                                hintText: '08:15',
                              ),
                              validator: _validateTime,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _controllers[index + 1],
                              keyboardType: TextInputType.datetime,
                              decoration: const InputDecoration(
                                labelText: 'Hora de fin',
                                hintText: '09:15',
                              ),
                              validator: (value) => _validateEnd(index, value),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Guardar horas'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class TaskDraft {
  const TaskDraft({
    required this.day,
    required this.subject,
    required this.message,
    required this.weekStart,
    required this.isExam,
    this.attachmentsToKeep = const [],
    this.attachmentsToUpload = const [],
  });

  final String day;
  final String subject;
  final String message;
  final DateTime weekStart;
  final bool isExam;
  final List<AttachmentItem> attachmentsToKeep;
  final List<PlatformFile> attachmentsToUpload;
}

class ReminderDraft {
  const ReminderDraft({
    required this.subject,
    required this.message,
    this.attachmentsToKeep = const [],
    this.attachmentsToUpload = const [],
  });

  final String subject;
  final String message;
  final List<AttachmentItem> attachmentsToKeep;
  final List<PlatformFile> attachmentsToUpload;
}

class TaskEditorSheet extends StatefulWidget {
  const TaskEditorSheet({
    super.key,
    required this.day,
    required this.subject,
    this.availableSubjects = const [],
    this.task,
    this.weekStart,
  });

  final String day;
  final String subject;
  final List<ClassSubject> availableSubjects;
  final TaskItem? task;
  final DateTime? weekStart;

  @override
  State<TaskEditorSheet> createState() => _TaskEditorSheetState();
}

class _TaskEditorSheetState extends State<TaskEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _messageController;
  late String _day;
  late String _subject;
  late DateTime _weekStart;
  late bool _isExam;
  late List<AttachmentItem> _attachmentsToKeep;
  final List<PlatformFile> _attachmentsToUpload = [];

  List<String> get _subjectOptions {
    final options = widget.availableSubjects.isEmpty
        ? subjects
        : widget.availableSubjects.map((subject) => subject.name).toList();
    return options.contains(_subject) ? options : [...options, _subject];
  }

  @override
  void initState() {
    super.initState();
    _messageController =
        TextEditingController(text: widget.task?.message ?? '');
    _day = widget.task?.day ?? widget.day;
    _subject = widget.task?.subject ?? widget.subject;
    _weekStart =
        mondayOf(widget.task?.weekStart ?? widget.weekStart ?? DateTime.now());
    _isExam = widget.task?.isExam ?? false;
    _attachmentsToKeep =
        List<AttachmentItem>.from(widget.task?.attachments ?? const []);
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _selectWeek() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _weekStart,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
      helpText: 'Elige cualquier día de la semana',
    );
    if (selected != null) setState(() => _weekStart = mondayOf(selected));
  }

  Future<void> _pickPdf() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) return;
    if (file.extension?.toLowerCase() != 'pdf') {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Solo puedes adjuntar archivos PDF.')),
      );
      return;
    }
    final size = await file.length();
    if (size == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se pudo determinar el tamaño del PDF.')),
      );
      return;
    }
    if (size > 10 * 1024 * 1024) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El PDF no puede superar los 10 MB.')),
      );
      return;
    }
    try {
      await file.readAsBytes();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudieron leer los datos del PDF.')),
      );
      return;
    }
    setState(() => _attachmentsToUpload.add(file));
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      TaskDraft(
        day: _day,
        subject: _subject,
        message: _messageController.text.trim().isEmpty
            ? 'Examen'
            : _messageController.text.trim(),
        weekStart: _weekStart,
        isExam: _isExam,
        attachmentsToKeep: _attachmentsToKeep,
        attachmentsToUpload: _attachmentsToUpload,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.task == null
                        ? 'Nueva tarea o examen'
                        : 'Editar apunte',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _day,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Día'),
                          items: calendarWeekdays
                              .map((day) => DropdownMenuItem(
                                  value: day, child: Text(day)))
                              .toList(),
                          onChanged: (value) => setState(() => _day = value!),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _subject,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'Asignatura'),
                          items: _subjectOptions
                              .map((subject) => DropdownMenuItem(
                                  value: subject, child: Text(subject)))
                              .toList(),
                          onChanged: (value) =>
                              setState(() => _subject = value!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _messageController,
                    maxLength: 500,
                    minLines: 3,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Detalles',
                      hintText: 'Describe la tarea o el examen',
                      alignLabelWithHint: true,
                    ),
                    validator: (value) =>
                        (value == null || value.trim().isEmpty) && !_isExam
                            ? 'Escribe los detalles o marca que es un examen.'
                            : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Marcar como examen'),
                    value: _isExam,
                    onChanged: (value) => setState(() => _isExam = value),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _selectWeek,
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                        'Semana del ${DateFormat('dd/MM/yyyy').format(_weekStart)}'),
                  ),
                  const SizedBox(height: 12),
                  Text('PDF adjuntos',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  for (final attachment in _attachmentsToKeep)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.picture_as_pdf_outlined),
                      title: Text(attachment.name),
                      subtitle: Text(
                          '${(attachment.sizeBytes / 1024 / 1024).toStringAsFixed(1)} MB'),
                      trailing: IconButton(
                        tooltip: 'Quitar PDF',
                        onPressed: () => setState(
                            () => _attachmentsToKeep.remove(attachment)),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  for (final file in _attachmentsToUpload)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.picture_as_pdf_outlined),
                      title: Text(file.name),
                      subtitle: const Text('Nuevo PDF'),
                      trailing: IconButton(
                        tooltip: 'Quitar PDF',
                        onPressed: () =>
                            setState(() => _attachmentsToUpload.remove(file)),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _attachmentsToKeep.length +
                                _attachmentsToUpload.length <
                            5
                        ? _pickPdf
                        : null,
                    icon: const Icon(Icons.attach_file),
                    label: const Text('Añadir PDF'),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Guardar'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class ReminderEditorSheet extends StatefulWidget {
  const ReminderEditorSheet({
    super.key,
    this.reminder,
    this.availableSubjects = const [],
  });

  final ReminderItem? reminder;
  final List<String> availableSubjects;

  @override
  State<ReminderEditorSheet> createState() => _ReminderEditorSheetState();
}

class _ReminderEditorSheetState extends State<ReminderEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _messageController;
  late String? _subject;
  late List<AttachmentItem> _attachmentsToKeep;
  final List<PlatformFile> _attachmentsToUpload = [];

  List<String> get _subjectOptions {
    final options =
        widget.availableSubjects.isEmpty ? subjects : widget.availableSubjects;
    final selected = _subject;
    return selected == null || options.contains(selected)
        ? options
        : [...options, selected];
  }

  @override
  void initState() {
    super.initState();
    _subject = widget.reminder?.subject;
    _messageController =
        TextEditingController(text: widget.reminder?.message ?? '');
    _attachmentsToKeep =
        List<AttachmentItem>.from(widget.reminder?.attachments ?? const []);
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _pickPdf() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) return;
    if (file.extension?.toLowerCase() != 'pdf') {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Solo puedes adjuntar archivos PDF.')),
      );
      return;
    }
    final size = await file.length();
    if (size == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se pudo determinar el tamaño del PDF.')),
      );
      return;
    }
    if (size > 10 * 1024 * 1024) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('El PDF no puede superar los 10 MB.')),
      );
      return;
    }
    try {
      await file.readAsBytes();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudieron leer los datos del PDF.')),
      );
      return;
    }
    setState(() => _attachmentsToUpload.add(file));
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      ReminderDraft(
        subject: _subject!,
        message: _messageController.text.trim(),
        attachmentsToKeep: _attachmentsToKeep,
        attachmentsToUpload: _attachmentsToUpload,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.reminder == null
                        ? 'Nuevo recordatorio'
                        : 'Editar recordatorio',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 18),
                  DropdownButtonFormField<String>(
                    initialValue: _subject,
                    decoration: const InputDecoration(labelText: 'Asignatura'),
                    items: _subjectOptions
                        .map((subject) => DropdownMenuItem(
                            value: subject, child: Text(subject)))
                        .toList(),
                    validator: (value) =>
                        value == null ? 'Selecciona una asignatura.' : null,
                    onChanged: (value) => setState(() => _subject = value),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _messageController,
                    maxLength: 500,
                    minLines: 3,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Contenido',
                      hintText: 'Temas, apuntes o información importante',
                      alignLabelWithHint: true,
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Escribe el contenido del recordatorio.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Text('PDF adjuntos',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  for (final attachment in _attachmentsToKeep)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.picture_as_pdf_outlined),
                      title: Text(attachment.name),
                      subtitle: Text(
                          '${(attachment.sizeBytes / 1024 / 1024).toStringAsFixed(1)} MB'),
                      trailing: IconButton(
                        tooltip: 'Quitar PDF',
                        onPressed: () => setState(
                            () => _attachmentsToKeep.remove(attachment)),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  for (final file in _attachmentsToUpload)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.picture_as_pdf_outlined),
                      title: Text(file.name),
                      subtitle: const Text('Nuevo PDF'),
                      trailing: IconButton(
                        tooltip: 'Quitar PDF',
                        onPressed: () =>
                            setState(() => _attachmentsToUpload.remove(file)),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _attachmentsToKeep.length +
                                _attachmentsToUpload.length <
                            5
                        ? _pickPdf
                        : null,
                    icon: const Icon(Icons.attach_file),
                    label: const Text('Añadir PDF'),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Guardar'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class AuthSheet extends StatefulWidget {
  const AuthSheet({super.key, required this.auth});

  final FirebaseAuth auth;

  @override
  State<AuthSheet> createState() => _AuthSheetState();
}

class _AuthSheetState extends State<AuthSheet> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _createAccount = false;
  bool _submitting = false;
  String? _feedback;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _feedback = null;
    });
    try {
      if (_createAccount) {
        await widget.auth.createUserWithEmailAndPassword(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
      } else {
        await widget.auth.signInWithEmailAndPassword(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
      }
      if (mounted) Navigator.pop(context);
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() => _feedback = _authErrorMessage(error));
    } catch (_) {
      if (mounted) {
        setState(() => _feedback =
            'No se pudo conectar con Firebase. Comprueba la conexión e inténtalo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _submitting = true;
      _feedback = null;
    });
    try {
      final provider = GoogleAuthProvider();
      if (kIsWeb) {
        await widget.auth.signInWithPopup(provider);
      } else {
        final googleSignIn = GoogleSignIn(
          scopes: ['email'],
          serverClientId:
              '470468226376-o007efsf7me1b2vrodcqb9kh3mf0tgvm.apps.googleusercontent.com',
        );
        final account = await googleSignIn.signIn();
        if (account == null) return;
        final authentication = await account.authentication;
        final idToken = authentication.idToken;
        if (idToken == null) {
          throw StateError('Google no devolvió un token de acceso.');
        }
        await widget.auth.signInWithCredential(
          GoogleAuthProvider.credential(
            idToken: idToken,
            accessToken: authentication.accessToken,
          ),
        );
      }
      if (mounted) Navigator.pop(context);
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() => _feedback = _authErrorMessage(error));
    } catch (error) {
      if (mounted) {
        setState(() => _feedback =
            'No se pudo iniciar sesión con Google. Comprueba la configuración del proveedor e inténtalo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _createAccount ? 'Crear cuenta' : 'Iniciar sesión',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _submitting ? null : _signInWithGoogle,
                      icon: const Icon(Icons.g_mobiledata, size: 26),
                      label: const Text('Continuar con Google'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Center(child: Text('o con correo electrónico')),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration:
                        const InputDecoration(labelText: 'Correo electrónico'),
                    validator: (value) => value == null || !value.contains('@')
                        ? 'Introduce un correo válido.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: const InputDecoration(labelText: 'Contraseña'),
                    validator: (value) => value == null || value.length < 6
                        ? 'La contraseña debe tener al menos 6 caracteres.'
                        : null,
                  ),
                  if (_feedback != null) ...[
                    const SizedBox(height: 12),
                    Text(_feedback!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.tertiary)),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: _submitting
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_createAccount
                              ? 'Crear cuenta'
                              : 'Iniciar sesión'),
                    ),
                  ),
                  Align(
                    alignment: Alignment.center,
                    child: TextButton(
                      onPressed: _submitting
                          ? null
                          : () => setState(() {
                                _createAccount = !_createAccount;
                                _feedback = null;
                              }),
                      child: Text(_createAccount
                          ? 'Ya tengo una cuenta'
                          : 'Crear una cuenta nueva'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

String _authErrorMessage(FirebaseAuthException error) => switch (error.code) {
      'email-already-in-use' => 'Ya existe una cuenta con ese correo.',
      'invalid-email' => 'El correo no tiene un formato válido.',
      'weak-password' => 'La contraseña es demasiado débil.',
      'user-not-found' ||
      'wrong-password' ||
      'invalid-credential' =>
        'El correo o la contraseña no son correctos.',
      'user-disabled' => 'Esta cuenta está desactivada.',
      'too-many-requests' =>
        'Demasiados intentos. Espera un momento e inténtalo de nuevo.',
      'network-request-failed' =>
        'No hay conexión con Firebase. Comprueba la configuración y tu conexión a Internet.',
      _ => error.message ?? 'No se pudo iniciar sesión.',
    };
