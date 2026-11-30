import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppThemePreset {
  const AppThemePreset({
    required this.id,
    required this.name,
    required this.color,
  });

  final String id;
  final String name;
  final Color color;

  static const defaultPreset = AppThemePreset(
      id: 'turquesa', name: 'Turquesa', color: Color(0xFF46C4B2));

  static const presets = [
    defaultPreset,
    AppThemePreset(id: 'oceano', name: 'Océano', color: Color(0xFF42A5F5)),
    AppThemePreset(id: 'violeta', name: 'Violeta', color: Color(0xFFB39DDB)),
    AppThemePreset(id: 'coral', name: 'Coral', color: Color(0xFFFF8A65)),
    AppThemePreset(id: 'rosa', name: 'Rosa', color: Color(0xFFF06292)),
  ];

  static AppThemePreset? fromId(String? id) {
    for (final preset in presets) {
      if (preset.id == id) return preset;
    }
    return null;
  }
}

class AppThemeController extends ChangeNotifier {
  static const _preferenceKey = 'taskdam_theme_preset_v1';

  AppThemePreset _selectedPreset = AppThemePreset.defaultPreset;
  String? _loadError;

  AppThemePreset get selectedPreset => _selectedPreset;
  String? get loadError => _loadError;

  Future<void> load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final savedId = preferences.getString(_preferenceKey);
      final preset = AppThemePreset.fromId(savedId);
      if (savedId != null && preset == null) {
        throw FormatException('El tema guardado no es válido: $savedId');
      }
      _selectedPreset = preset ?? AppThemePreset.defaultPreset;
      _loadError = null;
    } catch (error) {
      _loadError = 'No se pudo cargar el tema guardado: $error';
    }
    notifyListeners();
  }

  Future<void> selectPreset(AppThemePreset preset) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(_preferenceKey, preset.id);
    if (!saved) {
      throw StateError('No se pudo guardar la preferencia del tema.');
    }
    _selectedPreset = preset;
    _loadError = null;
    notifyListeners();
  }

  ThemeData get themeData {
    const ink = Color(0xFF172124);
    const surface = Color(0xFF222E31);
    const outline = Color(0xFF46565A);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _selectedPreset.color,
      brightness: Brightness.dark,
      surface: surface,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: ink,
      appBarTheme: const AppBarTheme(
        backgroundColor: ink,
        foregroundColor: Color(0xFFF3F5F3),
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: const CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          side: BorderSide(color: Color(0xFF344246)),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: outline),
        ),
      ),
    );
  }
}
