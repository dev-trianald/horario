import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'app_auth_service.dart';
import 'google_oauth_client.dart';

class GoogleDesktopOAuth implements GoogleOAuthClient {
  GoogleDesktopOAuth({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Random _random = Random.secure();

  @override
  Future<GoogleIdentityTokens> authorize({
    required String clientId,
    required List<String> scopes,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/oauth2callback';
    final verifier = _randomValue(64);
    final state = _randomValue(32);
    final challenge = base64Url
        .encode(sha256.convert(utf8.encode(verifier)).bytes)
        .replaceAll('=', '');
    final authorizationUri = Uri.https(
      'accounts.google.com',
      '/o/oauth2/v2/auth',
      {
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'response_type': 'code',
        'scope': scopes.join(' '),
        'state': state,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'access_type': 'offline',
      },
    );
    final callback = Completer<Uri>();
    final subscription = server.listen((request) async {
      if (request.uri.path != '/oauth2callback') {
        request.response
          ..statusCode = HttpStatus.notFound
          ..close();
        return;
      }
      final response = request.response..headers.contentType = ContentType.html;
      if (request.uri.queryParameters['state'] != state) {
        response
          ..statusCode = HttpStatus.badRequest
          ..write(
              'La respuesta de autenticación no es válida. Puedes cerrar esta ventana.')
          ..close();
        if (!callback.isCompleted) {
          callback.completeError(
            const AppAuthException(
              'invalid-oauth-state',
              'Google devolvió un estado OAuth no válido.',
            ),
          );
        }
        return;
      }
      final error = request.uri.queryParameters['error'];
      final code = request.uri.queryParameters['code'];
      if (error != null || code == null || code.isEmpty) {
        response
          ..statusCode = HttpStatus.badRequest
          ..write(
              'No se pudo completar el inicio de sesión. Puedes cerrar esta ventana.')
          ..close();
        if (!callback.isCompleted) {
          callback.completeError(AppAuthException(
            error ?? 'missing-oauth-code',
            error == 'access_denied'
                ? 'Se canceló el inicio de sesión con Google.'
                : 'Google no devolvió un código de autorización.',
          ));
        }
        return;
      }
      response
        ..statusCode = HttpStatus.ok
        ..write('Inicio de sesión completado. Puedes cerrar esta ventana.')
        ..close();
      if (!callback.isCompleted) callback.complete(request.uri);
    });

    try {
      await Process.start(
        'xdg-open',
        [authorizationUri.toString()],
        mode: ProcessStartMode.detached,
      );
      final callbackUri = await callback.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => throw const AppAuthException(
          'oauth-timeout',
          'Se agotó el tiempo de espera del inicio de sesión con Google.',
        ),
      );
      final response = await _client.post(
        Uri.https('oauth2.googleapis.com', '/token'),
        headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'client_id': clientId,
          'code': callbackUri.queryParameters['code']!,
          'code_verifier': verifier,
          'grant_type': 'authorization_code',
          'redirect_uri': redirectUri,
        },
      );
      final tokenResponse = _decodeResponse(response);
      final idToken = tokenResponse['id_token'] as String?;
      final accessToken = tokenResponse['access_token'] as String?;
      if (idToken == null || accessToken == null) {
        throw const AppAuthException(
          'invalid-oauth-response',
          'Google devolvió una respuesta de autenticación incompleta.',
        );
      }
      final userInfoResponse = await _client.get(
        Uri.https('openidconnect.googleapis.com', '/v1/userinfo'),
        headers: {'Authorization': 'Bearer $accessToken'},
      );
      final userInfo = _decodeResponse(userInfoResponse);
      final email = userInfo['email'] as String?;
      if (email == null || email.isEmpty) {
        throw const AppAuthException(
          'missing-google-email',
          'Google no devolvió el correo de la cuenta.',
        );
      }
      return GoogleIdentityTokens(
        idToken: idToken,
        accessToken: accessToken,
        email: email,
      );
    } finally {
      await subscription.cancel();
      await server.close(force: true);
    }
  }

  String _randomValue(int length) {
    const characters =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    return List.generate(
      length,
      (_) => characters[_random.nextInt(characters.length)],
    ).join();
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final decoded = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = decoded is Map<String, dynamic>
          ? decoded['error_description'] ?? decoded['error']
          : null;
      throw AppAuthException(
        'google-oauth-error',
        'Google OAuth respondió con HTTP ${response.statusCode}: '
            '${error ?? 'error desconocido'}.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Respuesta inesperada de Google OAuth.');
    }
    return decoded;
  }
}
