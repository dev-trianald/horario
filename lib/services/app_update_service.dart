import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'app_update_downloader.dart'
    if (dart.library.io) 'app_update_downloader_io.dart' as downloader;

class AppUpdate {
  const AppUpdate({
    required this.buildNumber,
    required this.name,
    required this.downloadUrl,
    this.sha256,
  });

  final int buildNumber;
  final String name;
  final Uri downloadUrl;
  final String? sha256;
}

class AppUpdateService {
  AppUpdateService({
    http.Client? client,
    Future<int> Function()? installedBuildNumber,
  })  : _client = client ?? http.Client(),
        _installedBuildNumber = installedBuildNumber ?? _readBuildNumber;

  static final _latestReleaseUri = Uri.https(
      'api.github.com', '/repos/dev-trianald/horario/releases/latest');
  static const _installChannel = MethodChannel('taskdam/app_update');

  final http.Client _client;
  final Future<int> Function() _installedBuildNumber;

  Future<AppUpdate?> checkForUpdate() async {
    final response = await _client.get(
      _latestReleaseUri,
      headers: const {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'TaskDAM-App-Updater',
      },
    );
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw StateError(
        'GitHub respondió con el código ${response.statusCode} al buscar actualizaciones.',
      );
    }

    final release = jsonDecode(response.body);
    if (release is! Map<String, dynamic>) {
      throw const FormatException(
          'La respuesta de actualizaciones no es válida.');
    }
    final tag = release['tag_name'];
    final match =
        tag is String ? RegExp(r'^taskdam-build-(\d+)$').firstMatch(tag) : null;
    if (match == null) {
      throw const FormatException(
        'La publicación de Android no contiene un número de compilación válido.',
      );
    }
    final buildNumber = int.parse(match.group(1)!);
    if (buildNumber <= await _installedBuildNumber()) return null;

    final assets = release['assets'];
    if (assets is! List) {
      throw const FormatException(
          'La publicación no contiene archivos válidos.');
    }
    Map<String, dynamic>? apk;
    for (final asset in assets) {
      if (asset is Map<String, dynamic> && asset['name'] == 'app-release.apk') {
        apk = asset;
        break;
      }
    }
    if (apk == null) {
      throw const FormatException(
          'La publicación no contiene el APK de TaskDAM.');
    }

    final downloadUrlValue = apk['browser_download_url'];
    final downloadUrl =
        downloadUrlValue is String ? Uri.tryParse(downloadUrlValue) : null;
    if (downloadUrl == null ||
        downloadUrl.scheme != 'https' ||
        downloadUrl.host != 'github.com' ||
        !downloadUrl.path
            .startsWith('/dev-trianald/horario/releases/download/')) {
      throw const FormatException(
          'El enlace de descarga del APK no es válido.');
    }
    final digest = apk['digest'];
    final sha256 = digest is String && digest.startsWith('sha256:')
        ? digest.substring('sha256:'.length)
        : null;
    if (sha256 != null && !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256)) {
      throw const FormatException('El checksum SHA-256 del APK no es válido.');
    }

    return AppUpdate(
      buildNumber: buildNumber,
      name: release['name'] as String? ?? tag as String,
      downloadUrl: downloadUrl,
      sha256: sha256,
    );
  }

  Future<String> downloadUpdate(
    AppUpdate update, {
    required void Function(double? progress) onProgress,
  }) async {
    final response =
        await _client.send(http.Request('GET', update.downloadUrl));
    if (response.statusCode != 200) {
      throw StateError(
        'GitHub respondió con el código ${response.statusCode} al descargar la actualización.',
      );
    }
    return downloader.saveApkResponse(
      response,
      expectedSha256: update.sha256,
      onProgress: onProgress,
    );
  }

  Future<void> installApk(String path) =>
      _installChannel.invokeMethod<void>('installApk', {'path': path});

  void dispose() => _client.close();

  static Future<int> _readBuildNumber() async {
    final buildNumber =
        await _installChannel.invokeMethod<int>('getBuildNumber');
    if (buildNumber == null) {
      throw StateError('No se pudo leer el número de compilación instalado.');
    }
    return buildNumber;
  }
}
