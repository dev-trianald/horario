import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class OfflineMutation {
  const OfflineMutation({
    required this.table,
    required this.id,
    required this.base,
    required this.local,
  });

  final String table;
  final String id;
  final Map<String, dynamic>? base;
  final Map<String, dynamic>? local;

  factory OfflineMutation.fromMap(Map<String, dynamic> map) => OfflineMutation(
        table: map['table'] as String,
        id: map['id'] as String,
        base: _copyMap(map['base']),
        local: _copyMap(map['local']),
      );

  Map<String, dynamic> toMap() => {
        'table': table,
        'id': id,
        'base': base,
        'local': local,
      };
}

class OfflineDataSnapshot {
  OfflineDataSnapshot({
    List<Map<String, dynamic>>? classes,
    List<Map<String, dynamic>>? tasks,
    List<Map<String, dynamic>>? reminders,
    List<OfflineMutation>? pendingMutations,
    this.hasCachedData = false,
  })  : classes = classes ?? [],
        tasks = tasks ?? [],
        reminders = reminders ?? [],
        pendingMutations = pendingMutations ?? [];

  final List<Map<String, dynamic>> classes;
  final List<Map<String, dynamic>> tasks;
  final List<Map<String, dynamic>> reminders;
  final List<OfflineMutation> pendingMutations;
  bool hasCachedData;

  factory OfflineDataSnapshot.fromMap(Map<String, dynamic> map) =>
      OfflineDataSnapshot(
        classes: _copyRows(map['classes']),
        tasks: _copyRows(map['tasks']),
        reminders: _copyRows(map['reminders']),
        pendingMutations: (map['pending_mutations'] as List<dynamic>? ?? [])
            .map((item) =>
                OfflineMutation.fromMap(Map<String, dynamic>.from(item as Map)))
            .toList(),
        hasCachedData: map['has_cached_data'] as bool? ?? false,
      );

  List<Map<String, dynamic>> rowsFor(String table) => switch (table) {
        'classes' => classes,
        'tasks' => tasks,
        'reminders' => reminders,
        _ => throw ArgumentError.value(table, 'table', 'Unknown table'),
      };

  void cacheRemoteRows(String table, List<Map<String, dynamic>> rows) {
    final target = rowsFor(table);
    target
      ..clear()
      ..addAll(rows.map((row) => Map<String, dynamic>.from(row)));
    hasCachedData = true;
    for (final mutation
        in pendingMutations.where((item) => item.table == table)) {
      _applyLocalRow(target, mutation.id, mutation.local);
    }
  }

  void queueMutation(OfflineMutation mutation) {
    hasCachedData = true;
    final existingIndex = pendingMutations.indexWhere(
      (item) => item.table == mutation.table && item.id == mutation.id,
    );
    final existing = existingIndex < 0 ? null : pendingMutations[existingIndex];
    final queued = OfflineMutation(
      table: mutation.table,
      id: mutation.id,
      base: existing == null ? mutation.base : existing.base,
      local: mutation.local == null ? null : Map.from(mutation.local!),
    );
    if (existingIndex < 0) {
      pendingMutations.add(queued);
    } else {
      pendingMutations[existingIndex] = queued;
    }
    _applyLocalRow(rowsFor(mutation.table), mutation.id, mutation.local);
  }

  void finishMutation(OfflineMutation mutation, Map<String, dynamic>? row) {
    pendingMutations.removeWhere(
      (item) => item.table == mutation.table && item.id == mutation.id,
    );
    _applyLocalRow(rowsFor(mutation.table), mutation.id, row);
  }

  Map<String, dynamic> toMap() => {
        'classes': classes,
        'tasks': tasks,
        'reminders': reminders,
        'pending_mutations':
            pendingMutations.map((mutation) => mutation.toMap()).toList(),
        'has_cached_data': hasCachedData,
      };

  static void _applyLocalRow(
    List<Map<String, dynamic>> rows,
    String id,
    Map<String, dynamic>? local,
  ) {
    rows.removeWhere((row) => row['id'] == id);
    if (local != null) rows.add(Map<String, dynamic>.from(local));
  }
}

class OfflineDataStore {
  static const _keyPrefix = 'taskdam_offline_data_v1_';

  Future<OfflineDataSnapshot> load(String userId) async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString('$_keyPrefix$userId');
    if (encoded == null) return OfflineDataSnapshot();
    final decoded = jsonDecode(encoded);
    if (decoded is! Map) {
      throw const FormatException('Los datos sin conexión no son válidos.');
    }
    return OfflineDataSnapshot.fromMap(Map<String, dynamic>.from(decoded));
  }

  Future<void> save(String userId, OfflineDataSnapshot snapshot) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      '$_keyPrefix$userId',
      jsonEncode(snapshot.toMap()),
    );
  }
}

Map<String, dynamic>? _copyMap(Object? value) =>
    value == null ? null : Map<String, dynamic>.from(value as Map);

List<Map<String, dynamic>> _copyRows(Object? value) =>
    (value as List<dynamic>? ?? [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
