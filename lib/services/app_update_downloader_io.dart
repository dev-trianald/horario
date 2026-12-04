import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<String> saveApkResponse(
  http.StreamedResponse response, {
  required String? expectedSha256,
  required void Function(double? progress) onProgress,
}) async {
  final temporaryDirectory = await getTemporaryDirectory();
  final file = File(p.join(temporaryDirectory.path, 'taskdam-update.apk'));
  final sink = file.openWrite();
  var downloadedBytes = 0;
  var sinkClosed = false;
  try {
    await for (final chunk in response.stream) {
      sink.add(chunk);
      downloadedBytes += chunk.length;
      final totalBytes = response.contentLength;
      onProgress(totalBytes == null || totalBytes <= 0
          ? null
          : (downloadedBytes / totalBytes).clamp(0, 1).toDouble());
    }
    await sink.flush();
    await sink.close();
    sinkClosed = true;

    if (expectedSha256 != null) {
      final actualSha256 = await sha256.bind(file.openRead()).first;
      if (actualSha256.toString() != expectedSha256.toLowerCase()) {
        throw StateError('La firma SHA-256 del APK no coincide.');
      }
    }
    onProgress(1);
    return file.path;
  } catch (_) {
    if (!sinkClosed) await sink.close();
    if (await file.exists()) await file.delete();
    rethrow;
  }
}
