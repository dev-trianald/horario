import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'screens/home_screen.dart';
import 'services/app_update_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var supabaseConfigured = false;
  String? configurationError;
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  if (supabaseUrl.isEmpty || supabasePublishableKey.isEmpty) {
    configurationError =
        'Configura SUPABASE_URL y SUPABASE_PUBLISHABLE_KEY al ejecutar la app.';
  } else {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        anonKey: supabasePublishableKey,
      );
      supabaseConfigured = true;
    } catch (error) {
      configurationError = error.toString();
    }
  }

  runApp(TaskDamApp(
    supabaseConfigured: supabaseConfigured,
    configurationError: configurationError,
  ));
}

class TaskDamApp extends StatefulWidget {
  const TaskDamApp({
    super.key,
    required this.supabaseConfigured,
    this.configurationError,
  });

  final bool supabaseConfigured;
  final String? configurationError;

  @override
  State<TaskDamApp> createState() => _TaskDamAppState();
}

class _TaskDamAppState extends State<TaskDamApp> {
  final AppThemeController _themeController = AppThemeController();
  final AppUpdateService _appUpdateService = AppUpdateService();

  @override
  void initState() {
    super.initState();
    unawaited(_themeController.load());
  }

  @override
  void dispose() {
    _themeController.dispose();
    _appUpdateService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _themeController,
      builder: (context, _) => MaterialApp(
        title: 'TaskDAM',
        debugShowCheckedModeBanner: false,
        theme: _themeController.themeData,
        home: widget.supabaseConfigured
            ? HomeScreen(
                client: Supabase.instance.client,
                themeController: _themeController,
                appUpdateService:
                    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                        ? _appUpdateService
                        : null,
              )
            : ConfigurationPage(error: widget.configurationError),
      ),
    );
  }
}

class ConfigurationPage extends StatelessWidget {
  const ConfigurationPage({super.key, this.error});

  final String? error;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.calendar_month,
                      size: 42, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 20),
                  Text('TaskDAM',
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 12),
                  const Text(
                    'Configura la URL y la clave pública de Supabase mediante SUPABASE_URL y SUPABASE_PUBLISHABLE_KEY.',
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
}
