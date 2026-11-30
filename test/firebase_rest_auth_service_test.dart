import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:taskdam/services/app_auth_service.dart';
import 'package:taskdam/services/firebase_rest_auth_service.dart';
import 'package:taskdam/services/google_desktop_oauth.dart';

void main() {
  test('restores a Firebase session and reloads the account profile', () async {
    final tokenStore = _MemoryTokenStore()
      ..values['firebase_refresh_token'] = 'old-refresh';
    final auth = FirebaseRestAuthService(
      apiKey: 'firebase-api-key',
      googleDesktopClientId: '',
      tokenStore: tokenStore,
      client: MockClient((request) async {
        if (request.url.host == 'securetoken.googleapis.com') {
          expect(request.body, contains('old-refresh'));
          return http.Response(
            jsonEncode({
              'id_token': 'new-id-token',
              'refresh_token': 'new-refresh-token',
              'user_id': 'user-1',
              'expires_in': '3600',
            }),
            200,
          );
        }
        expect(request.url.path, '/v1/accounts:lookup');
        return http.Response(
          jsonEncode({
            'users': [
              {
                'localId': 'user-1',
                'email': 'user@example.com',
                'displayName': 'User One',
              },
            ],
          }),
          200,
        );
      }),
    );

    await auth.restoreSession();

    expect(auth.currentUser?.uid, 'user-1');
    expect(auth.currentUser?.email, 'user@example.com');
    expect(auth.currentUser?.displayName, 'User One');
    expect(tokenStore.values['firebase_refresh_token'], 'new-refresh-token');
    expect(await auth.getIdToken(), 'new-id-token');
  });

  test('federates Google desktop identity through Firebase Auth REST',
      () async {
    late Map<String, dynamic> firebaseRequest;
    final oauth = _FakeGoogleDesktopOAuth();
    final auth = FirebaseRestAuthService(
      apiKey: 'firebase-api-key',
      googleDesktopClientId: 'desktop-client-id',
      tokenStore: _MemoryTokenStore(),
      googleOAuth: oauth,
      client: MockClient((request) async {
        firebaseRequest = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'localId': 'google-user',
            'email': 'google@example.com',
            'displayName': 'Google User',
            'idToken': 'firebase-id-token',
            'refreshToken': 'firebase-refresh-token',
            'expiresIn': '3600',
          }),
          200,
        );
      }),
    );

    final user = await auth.signInWithGoogle();

    expect(oauth.scopes, containsAll(['openid', 'email']));
    expect(user.email, 'google@example.com');
    expect(firebaseRequest['requestUri'], 'http://localhost');
    expect(
      firebaseRequest['postBody'],
      'id_token=google-id-token&providerId=google.com',
    );
    expect(auth.currentUser?.uid, 'google-user');
  });

  test('requests the Calendar permission separately from sign-in scopes',
      () async {
    final oauth = _FakeGoogleDesktopOAuth();
    final auth = FirebaseRestAuthService(
      apiKey: 'firebase-api-key',
      googleDesktopClientId: 'desktop-client-id',
      tokenStore: _MemoryTokenStore(),
      googleOAuth: oauth,
      client: MockClient((_) async => http.Response('{}', 200)),
    );

    final tokens = await auth.authorizeGoogleCalendar();

    expect(oauth.scopes,
        contains('https://www.googleapis.com/auth/calendar.events'));
    expect(tokens.accessToken, 'google-access-token');
    expect(tokens.email, 'google@example.com');
  });
}

class _MemoryTokenStore implements AuthTokenStore {
  final Map<String, String> values = {};

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

class _FakeGoogleDesktopOAuth extends GoogleDesktopOAuth {
  List<String>? scopes;

  @override
  Future<GoogleIdentityTokens> authorize({
    required String clientId,
    required List<String> scopes,
  }) async {
    expect(clientId, 'desktop-client-id');
    this.scopes = scopes;
    return const GoogleIdentityTokens(
      idToken: 'google-id-token',
      accessToken: 'google-access-token',
      email: 'google@example.com',
    );
  }
}
