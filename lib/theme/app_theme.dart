import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppThemePreset {
  const AppThemePreset({
    required this.id,
    required this.name,
    required this.color,
    required this.backgroundColor,
    required this.surfaceColor,
    required this.outlineColor,
    required this.borderColor,
  });

  final String id;
  final String name;
  final Color color;
  final Color backgroundColor;
  final Color surfaceColor;
  final Color outlineColor;
  final Color borderColor;

  static const defaultPreset = AppThemePreset(
    id: 'turquesa',
    name: 'Turquesa',
    color: Color(0xFF46C4B2),
    backgroundColor: Color(0xFF172124),
    surfaceColor: Color(0xFF222E31),
    outlineColor: Color(0xFF46565A),
    borderColor: Color(0xFF344246),
  );

  static const presets = [
    defaultPreset,
    AppThemePreset(
      id: 'oceano',
      name: 'Océano',
      color: Color(0xFF42A5F5),
      backgroundColor: Color(0xFF111C2B),
      surfaceColor: Color(0xFF1B2A3A),
      outlineColor: Color(0xFF405775),
      borderColor: Color(0xFF2D4055),
    ),
    AppThemePreset(
      id: 'violeta',
      name: 'Violeta',
      color: Color(0xFFB39DDB),
      backgroundColor: Color(0xFF1D1927),
      surfaceColor: Color(0xFF2A2336),
      outlineColor: Color(0xFF594B6C),
      borderColor: Color(0xFF42374F),
    ),
    AppThemePreset(
      id: 'coral',
      name: 'Coral',
      color: Color(0xFFFF8A65),
      backgroundColor: Color(0xFF241A18),
      surfaceColor: Color(0xFF33231F),
      outlineColor: Color(0xFF67473C),
      borderColor: Color(0xFF4D3831),
    ),
    AppThemePreset(
      id: 'rosa',
      name: 'Rosa',
      color: Color(0xFFF06292),
      backgroundColor: Color(0xFF251821),
      surfaceColor: Color(0xFF33212D),
      outlineColor: Color(0xFF664356),
      borderColor: Color(0xFF4E3544),
    ),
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
    final preset = _selectedPreset;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: preset.color,
      brightness: Brightness.dark,
      surface: preset.surfaceColor,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: preset.backgroundColor,
      appBarTheme: AppBarTheme(
        backgroundColor: preset.backgroundColor,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: preset.surfaceColor,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          side: BorderSide(color: preset.borderColor),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: preset.outlineColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: preset.outlineColor),
        ),
        fillColor: preset.surfaceColor,
      ),
    );
  }
}
