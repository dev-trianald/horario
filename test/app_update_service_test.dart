import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:taskdam/services/app_update_service.dart';

void main() {
  test('finds a newer APK and reads its download checksum', () async {
    final service = AppUpdateService(
      installedBuildNumber: () async => 100001,
      client: MockClient((request) async {
        expect(request.url.path, '/repos/dev-trianald/horario/releases/latest');
        return http.Response(
          jsonEncode({
            'tag_name': 'taskdam-build-100002',
            'name': 'TaskDAM Android 100002',
            'assets': [
              {
                'name': 'app-release.apk',
                'browser_download_url':
                    'https://github.com/dev-trianald/horario/releases/download/taskdam-build-100002/app-release.apk',
                'digest': 'sha256:${List.filled(64, 'a').join()}',
              },
            ],
          }),
          200,
        );
      }),
    );

    final update = await service.checkForUpdate();

    expect(update?.buildNumber, 100002);
    expect(update?.name, 'TaskDAM Android 100002');
    expect(update?.sha256, List.filled(64, 'a').join());
    expect(update?.downloadUrl.host, 'github.com');
    service.dispose();
  });

  test('does not offer an update when the installed build is current',
      () async {
    final service = AppUpdateService(
      installedBuildNumber: () async => 100002,
      client: MockClient((_) async => http.Response(
            jsonEncode({
              'tag_name': 'taskdam-build-100002',
              'assets': [],
            }),
            200,
          )),
    );

    expect(await service.checkForUpdate(), isNull);
    service.dispose();
  });

  test('returns no update before the first release has been published',
      () async {
    final service = AppUpdateService(
      installedBuildNumber: () async => 1,
      client: MockClient((_) async => http.Response('', 404)),
    );

    expect(await service.checkForUpdate(), isNull);
    service.dispose();
  });
}
