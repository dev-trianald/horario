import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_theme.dart';
import 'edit_sheets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.client,
    required this.themeController,
    required this.isCalendarConnected,
    required this.isCalendarBusy,
    required this.onToggleCalendar,
    this.onCheckForUpdates,
  });

  final SupabaseClient client;
  final AppThemeController themeController;
  final bool Function() isCalendarConnected;
  final bool Function() isCalendarBusy;
  final Future<void> Function() onToggleCalendar;
  final Future<void> Function()? onCheckForUpdates;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();
  String? _themeError;
  String? _accountError;
  bool _checkingForUpdates = false;

  Future<void> _showSignIn() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => AuthSheet(client: widget.client),
    );
  }

  Future<void> _selectTheme(AppThemePreset preset) async {
    setState(() => _themeError = null);
    try {
      await widget.themeController.selectPreset(preset);
    } catch (error) {
      if (mounted) {
        setState(() => _themeError = 'No se pudo guardar el tema: $error');
      }
    }
  }

  Future<void> _toggleCalendar() async {
    setState(() => _accountError = null);
    await widget.onToggleCalendar();
    if (mounted) setState(() {});
  }

  Future<void> _signOut() async {
    setState(() => _accountError = null);
    try {
      await widget.client.auth.signOut();
    } catch (error) {
      if (mounted) {
        setState(() => _accountError = 'No se pudo cerrar sesión: $error');
      }
    }
  }

  Future<void> _checkForUpdates() async {
    final check = widget.onCheckForUpdates;
    if (check == null || _checkingForUpdates) return;
    setState(() => _checkingForUpdates = true);
    try {
      await check();
    } finally {
      if (mounted) setState(() => _checkingForUpdates = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Ajustes')),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                Text(
                  'Aplicación',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FutureBuilder<PackageInfo>(
                          future: _packageInfo,
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return Text(
                                'No se pudo consultar la versión: ${snapshot.error}',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              );
                            }
                            if (!snapshot.hasData) {
                              return const Text('Consultando versión…');
                            }
                            final info = snapshot.data!;
                            return Text(
                              'Versión ${info.version}+${info.buildNumber}',
                              style: Theme.of(context).textTheme.bodyLarge,
                            );
                          },
                        ),
                        if (widget.onCheckForUpdates != null) ...[
                          const SizedBox(height: 12),
                          FilledButton.tonalIcon(
                            onPressed:
                                _checkingForUpdates ? null : _checkForUpdates,
                            icon: _checkingForUpdates
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.system_update_alt),
                            label: Text(
                              _checkingForUpdates
                                  ? 'Buscando actualizaciones…'
                                  : 'Buscar actualizaciones',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Cuenta',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: StreamBuilder<AuthState>(
                      stream: widget.client.auth.onAuthStateChange,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Text(
                            'No se pudo consultar la cuenta: ${snapshot.error}',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          );
                        }
                        final user = snapshot.data?.session?.user ??
                            widget.client.auth.currentUser;
                        if (user == null) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('No has iniciado sesión.'),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _showSignIn,
                                icon: const Icon(Icons.login),
                                label: const Text('Iniciar sesión'),
                              ),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.email ?? 'Cuenta conectada',
                              style: Theme.of(context).textTheme.bodyLarge,
                            ),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: widget.isCalendarBusy()
                                  ? null
                                  : _toggleCalendar,
                              icon: Icon(
                                widget.isCalendarConnected()
                                    ? Icons.event_busy_outlined
                                    : Icons.calendar_month_outlined,
                              ),
                              label: Text(
                                widget.isCalendarBusy()
                                    ? 'Conectando Calendar…'
                                    : widget.isCalendarConnected()
                                        ? 'Desconectar Google Calendar'
                                        : 'Conectar Google Calendar',
                              ),
                            ),
                            const SizedBox(height: 8),
                            FilledButton.tonalIcon(
                              onPressed: _signOut,
                              icon: const Icon(Icons.logout),
                              label: const Text('Cerrar sesión'),
                            ),
                            if (_accountError != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _accountError!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Tema y colores',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: AnimatedBuilder(
                      animation: widget.themeController,
                      builder: (context, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Elige el fondo, las superficies y el color principal de la aplicación.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final preset in AppThemePreset.presets)
                                ChoiceChip(
                                  avatar: CircleAvatar(
                                    radius: 8,
                                    backgroundColor: preset.color,
                                  ),
                                  label: Text(preset.name),
                                  selected: widget
                                          .themeController.selectedPreset.id ==
                                      preset.id,
                                  onSelected: (_) => _selectTheme(preset),
                                ),
                            ],
                          ),
                          if (widget.themeController.loadError != null ||
                              _themeError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _themeError ?? widget.themeController.loadError!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
