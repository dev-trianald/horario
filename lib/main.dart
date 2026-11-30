import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

import 'firebase_options.dart';
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var firebaseConfigured = false;
  String? configurationError;

  try {
    final options = DefaultFirebaseOptions.currentPlatform;
    firebaseConfigured = options.apiKey.isNotEmpty &&
        options.appId.isNotEmpty &&
        options.messagingSenderId.isNotEmpty &&
        options.projectId.isNotEmpty;
    if (firebaseConfigured) {
      await initializeFirebase();
    } else {
      configurationError =
          'Faltan las opciones de Firebase de esta plataforma.';
    }
  } catch (error) {
    configurationError = error.toString();
  }

  runApp(TaskDamApp(
    firebaseConfigured: firebaseConfigured,
    configurationError: configurationError,
  ));
}

class TaskDamApp extends StatefulWidget {
  const TaskDamApp({
    super.key,
    required this.firebaseConfigured,
    this.configurationError,
  });

  final bool firebaseConfigured;
  final String? configurationError;

  @override
  State<TaskDamApp> createState() => _TaskDamAppState();
}

class _TaskDamAppState extends State<TaskDamApp> {
  final AppThemeController _themeController = AppThemeController();

  @override
  void initState() {
    super.initState();
    unawaited(_themeController.load());
  }

  @override
  void dispose() {
    _themeController.dispose();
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
        home: widget.firebaseConfigured
            ? HomeScreen(
                auth: FirebaseAuth.instance,
                firestore: FirebaseFirestore.instance,
                themeController: _themeController,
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
                  if (defaultTargetPlatform == TargetPlatform.linux) ...[
                    const Text(
                      'La versión de escritorio para Linux no puede conectarse a Firebase: Firebase Authentication y Cloud Firestore no tienen soporte nativo para Linux en esta app. No se soluciona ejecutando flutterfire configure.',
                    ),
                    const SizedBox(height: 12),
                    const Text('Mientras tanto, puedes usar la versión web:'),
                    const SelectableText('https://horario-eba89.web.app/'),
                  ] else ...[
                    const Text(
                      'Configura Firebase ejecutando flutterfire configure desde la raíz del proyecto. El asistente generará las opciones necesarias para web, Android e iOS.',
                    ),
                  ],
                  if (error != null &&
                      defaultTargetPlatform != TargetPlatform.linux) ...[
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
