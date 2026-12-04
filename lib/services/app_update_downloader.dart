import 'package:http/http.dart' as http;

Future<String> saveApkResponse(
  http.StreamedResponse response, {
  required String? expectedSha256,
  required void Function(double? progress) onProgress,
}) =>
    Future.error(UnsupportedError('Las actualizaciones requieren Android.'));
