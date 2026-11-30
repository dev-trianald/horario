import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taskdam/screens/home_screen.dart';
import 'package:taskdam/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('mobile home shows settings and personal calendar navigation',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    final themeController = AppThemeController();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      themeController.dispose();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        auth: MockFirebaseAuth(),
        firestore: FakeFirebaseFirestore(),
        themeController: themeController,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Ajustes'), findsOneWidget);
    expect(find.text('Calendario'), findsOneWidget);

    await tester.tap(find.byTooltip('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('Tema y colores'), findsOneWidget);
  });

  testWidgets('settings exposes account options and persists the theme',
      (tester) async {
    final themeController = AppThemeController();
    await themeController.load();
    final preferences = await SharedPreferences.getInstance();

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        auth: MockFirebaseAuth(),
        firestore: FakeFirebaseFirestore(),
        themeController: themeController,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ajustes'));
    await tester.pumpAndSettle();

    expect(find.text('Cuenta'), findsOneWidget);
    expect(find.text('Tema y colores'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);

    await tester.tap(find.text('Océano'));
    await tester.pumpAndSettle();

    expect(themeController.selectedPreset.id, 'oceano');
    expect(preferences.getString('taskdam_theme_preset_v1'), 'oceano');
    final theme = themeController.themeData;
    expect(
      theme.scaffoldBackgroundColor,
      isNot(AppThemePreset.defaultPreset.backgroundColor),
    );
    expect(
      theme.cardTheme.color,
      isNot(AppThemePreset.defaultPreset.surfaceColor),
    );
    expect(
      theme.inputDecorationTheme.fillColor,
      isNot(AppThemePreset.defaultPreset.surfaceColor),
    );
    expect(
      theme.colorScheme.primary,
      isNot(ColorScheme.fromSeed(
        seedColor: AppThemePreset.defaultPreset.color,
        brightness: Brightness.dark,
        surface: const Color(0xFF222E31),
      ).primary),
    );

    final restoredController = AppThemeController();
    await restoredController.load();
    expect(restoredController.selectedPreset.id, 'oceano');
    restoredController.dispose();

    await tester.pumpWidget(const SizedBox.shrink());
    themeController.dispose();
  });

  testWidgets('settings shows signed-in account controls and signs out',
      (tester) async {
    final auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: 'settings-user', email: 'user@example.com'),
    );
    final themeController = AppThemeController();
    await themeController.load();

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        auth: auth,
        firestore: FakeFirebaseFirestore(),
        themeController: themeController,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ajustes'));
    await tester.pumpAndSettle();

    expect(find.text('user@example.com'), findsOneWidget);
    expect(find.text('Conectar Google Calendar'), findsOneWidget);
    expect(find.text('Cerrar sesión'), findsOneWidget);

    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();

    expect(find.text('No has iniciado sesión.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    themeController.dispose();
  });
}
