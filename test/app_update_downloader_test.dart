import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:taskdam/services/app_update_downloader_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temporaryDirectory;
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    temporaryDirectory =
        await Directory.systemTemp.createTemp('taskdam-update');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      pathProviderChannel,
      (call) async => temporaryDirectory.path,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    await temporaryDirectory.delete(recursive: true);
  });

  test('saves the APK and reports download progress', () async {
    final bytes = [1, 2, 3, 4];
    final progress = <double?>[];
    final path = await saveApkResponse(
      http.StreamedResponse(
        Stream.value(bytes),
        200,
        contentLength: bytes.length,
      ),
      expectedSha256: sha256.convert(bytes).toString(),
      onProgress: progress.add,
    );

    expect(await File(path).readAsBytes(), bytes);
    expect(progress.last, 1);
  });

  test('deletes a downloaded APK when its checksum does not match', () async {
    await expectLater(
      saveApkResponse(
        http.StreamedResponse(Stream.value([1, 2, 3]), 200),
        expectedSha256: List.filled(64, '0').join(),
        onProgress: (_) {},
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      File('${temporaryDirectory.path}/taskdam-update.apk').existsSync(),
      isFalse,
    );
  });
}
