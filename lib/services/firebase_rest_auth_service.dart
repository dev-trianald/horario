import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'app_auth_service.dart';
import 'google_desktop_oauth_stub.dart'
    if (dart.library.io) 'google_desktop_oauth.dart';
import 'google_oauth_client.dart';

abstract interface class AuthTokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureAuthTokenStore implements AuthTokenStore {
  SecureAuthTokenStore(this._storage);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class FirebaseRestAuthService implements AppAuthService {
  FirebaseRestAuthService({
    required String apiKey,
    required AuthTokenStore tokenStore,
    required String googleDesktopClientId,
    http.Client? client,
    GoogleOAuthClient? googleOAuth,
  })  : _apiKey = apiKey,
        _googleDesktopClientId = googleDesktopClientId,
        _tokenStore = tokenStore,
        _client = client ?? http.Client(),
        _googleOAuth = googleOAuth ?? GoogleDesktopOAuth();

  static const _refreshTokenKey = 'firebase_refresh_token';

  final String _apiKey;
  final String _googleDesktopClientId;
  final AuthTokenStore _tokenStore;
  final http.Client _client;
  final GoogleOAuthClient _googleOAuth;
  final StreamController<AppUser?> _changes =
      StreamController<AppUser?>.broadcast();

  AppUser? _user;
  String? _idToken;
  String? _refreshToken;
  DateTime? _expiresAt;

  @override
  AppUser? get currentUser => _user;

  Future<void> restoreSession() async {
    final refreshToken = await _tokenStore.read(_refreshTokenKey);
    if (refreshToken == null || refreshToken.isEmpty) return;
    _refreshToken = refreshToken;
    try {
      await _refreshSession();
      _changes.add(_user);
    } on AppAuthException {
      await signOut();
    }
  }

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield _user;
    yield* _changes.stream;
  }

  @override
  Future<AppUser> signInWithEmailAndPassword(
      String email, String password) async {
    final response = await _postIdentity(
      'accounts:signInWithPassword',
      {'email': email, 'password': password, 'returnSecureToken': true},
    );
    return _acceptIdentity(response);
  }

  @override
  Future<AppUser> createUserWithEmailAndPassword(
      String email, String password) async {
    final response = await _postIdentity(
      'accounts:signUp',
      {'email': email, 'password': password, 'returnSecureToken': true},
    );
    return _acceptIdentity(response);
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    final tokens = await _authorizeGoogle(const ['openid', 'email']);
    final response = await _postIdentity(
      'accounts:signInWithIdp',
      {
        'requestUri': 'http://localhost',
        'postBody':
            'id_token=${Uri.encodeQueryComponent(tokens.idToken)}&providerId=google.com',
        'returnIdpCredential': true,
        'returnSecureToken': true,
      },
    );
    return _acceptIdentity(response);
  }

  @override
  Future<GoogleIdentityTokens> authorizeGoogleCalendar() =>
      _authorizeGoogle(const [
        'openid',
        'email',
        'https://www.googleapis.com/auth/calendar.events',
      ]);

  Future<GoogleIdentityTokens> _authorizeGoogle(List<String> scopes) {
    if (_googleDesktopClientId.isEmpty) {
      throw const AppAuthException(
        'google-oauth-not-configured',
        'Falta configurar el cliente OAuth de escritorio de Google.',
      );
    }
    return _googleOAuth.authorize(
      clientId: _googleDesktopClientId,
      scopes: scopes,
    );
  }

  @override
  Future<void> signOut() async {
    _user = null;
    _idToken = null;
    _refreshToken = null;
    _expiresAt = null;
    await _tokenStore.delete(_refreshTokenKey);
    _changes.add(null);
  }

  @override
  Future<String> getIdToken() async {
    if (_user == null) {
      throw const AppAuthException(
        'unauthenticated',
        'Inicia sesión para acceder a tus datos.',
      );
    }
    if (_idToken == null ||
        _expiresAt == null ||
        DateTime.now().isAfter(_expiresAt!.subtract(
          const Duration(minutes: 1),
        ))) {
      await _refreshSession();
    }
    return _idToken!;
  }

  Future<Map<String, dynamic>> _postIdentity(
    String endpoint,
    Map<String, Object> body,
  ) async {
    final response = await _client.post(
      Uri.https('identitytoolkit.googleapis.com', '/v1/$endpoint', {
        'key': _apiKey,
      }),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _authError(decoded);
    }
    return decoded;
  }

  Future<AppUser> _acceptIdentity(Map<String, dynamic> response) async {
    final user = _userFromResponse(response);
    final idToken = response['idToken'] as String?;
    final refreshToken = response['refreshToken'] as String?;
    final expiresIn = int.tryParse(response['expiresIn']?.toString() ?? '');
    if (idToken == null || refreshToken == null || expiresIn == null) {
      throw const AppAuthException(
        'invalid-auth-response',
        'Firebase devolvió una respuesta de autenticación incompleta.',
      );
    }
    await _tokenStore.write(_refreshTokenKey, refreshToken);
    _user = user;
    _idToken = idToken;
    _refreshToken = refreshToken;
    _expiresAt = DateTime.now().add(Duration(seconds: expiresIn));
    _changes.add(user);
    return user;
  }

  Future<void> _refreshSession() async {
    final refreshToken = _refreshToken;
    if (refreshToken == null) {
      throw const AppAuthException(
        'unauthenticated',
        'La sesión ha caducado. Inicia sesión de nuevo.',
      );
    }
    final response = await _client.post(
      Uri.https('securetoken.googleapis.com', '/v1/token', {'key': _apiKey}),
      headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
      },
    );
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _authError(decoded);
    }
    final idToken = decoded['id_token'] as String?;
    final newRefreshToken = decoded['refresh_token'] as String?;
    final userId = decoded['user_id'] as String?;
    final expiresIn = int.tryParse(decoded['expires_in']?.toString() ?? '');
    if (idToken == null ||
        newRefreshToken == null ||
        userId == null ||
        expiresIn == null) {
      throw const AppAuthException(
        'invalid-auth-response',
        'Firebase devolvió una respuesta de sesión incompleta.',
      );
    }
    _idToken = idToken;
    _refreshToken = newRefreshToken;
    _expiresAt = DateTime.now().add(Duration(seconds: expiresIn));
    await _tokenStore.write(_refreshTokenKey, newRefreshToken);
    final existingUser = _user;
    _user = existingUser != null
        ? AppUser(
            uid: userId,
            email: existingUser.email,
            displayName: existingUser.displayName,
          )
        : await _lookupUser(idToken, userId);
  }

  Future<AppUser> _lookupUser(String idToken, String userId) async {
    final response = await _client.post(
      Uri.https('identitytoolkit.googleapis.com', '/v1/accounts:lookup', {
        'key': _apiKey,
      }),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'idToken': idToken}),
    );
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _authError(decoded);
    }
    final users = decoded['users'];
    if (users is! List ||
        users.isEmpty ||
        users.first is! Map<String, dynamic>) {
      throw const AppAuthException(
        'invalid-auth-response',
        'Firebase no devolvió los datos de la cuenta.',
      );
    }
    final user = users.first as Map<String, dynamic>;
    if (user['localId'] != userId) {
      throw const AppAuthException(
        'invalid-auth-response',
        'Firebase devolvió una cuenta distinta a la sesión.',
      );
    }
    return AppUser(
      uid: userId,
      email: user['email'] as String?,
      displayName: user['displayName'] as String?,
    );
  }

  AppUser _userFromResponse(Map<String, dynamic> response) {
    final uid = response['localId'] as String?;
    if (uid == null || uid.isEmpty) {
      throw const AppAuthException(
        'invalid-auth-response',
        'Firebase no devolvió el identificador de usuario.',
      );
    }
    return AppUser(
      uid: uid,
      email: response['email'] as String?,
      displayName: response['displayName'] as String?,
    );
  }

  AppAuthException _authError(Map<String, dynamic> response) {
    final code = response['error'] is Map<String, dynamic>
        ? (response['error'] as Map<String, dynamic>)['message']?.toString()
        : null;
    final mappedCode = switch (code) {
      'EMAIL_EXISTS' => 'email-already-in-use',
      'INVALID_EMAIL' => 'invalid-email',
      'WEAK_PASSWORD' ||
      'WEAK_PASSWORD : Password should be at least 6 characters' =>
        'weak-password',
      'EMAIL_NOT_FOUND' ||
      'INVALID_PASSWORD' ||
      'INVALID_LOGIN_CREDENTIALS' =>
        'invalid-credential',
      'USER_DISABLED' => 'user-disabled',
      'TOO_MANY_ATTEMPTS_TRY_LATER' => 'too-many-requests',
      'INVALID_IDP_RESPONSE' => 'invalid-credential',
      _ => 'firebase-auth-error',
    };
    final message = switch (mappedCode) {
      'email-already-in-use' => 'Ya existe una cuenta con ese correo.',
      'invalid-email' => 'El correo no tiene un formato válido.',
      'weak-password' => 'La contraseña debe tener al menos 6 caracteres.',
      'invalid-credential' => 'El correo o la contraseña no son correctos.',
      'user-disabled' => 'Esta cuenta está desactivada.',
      'too-many-requests' =>
        'Demasiados intentos. Espera un momento e inténtalo de nuevo.',
      _ =>
        'Firebase no pudo autenticar la cuenta: ${code ?? 'error desconocido'}.',
    };
    return AppAuthException(mappedCode, message);
  }
}
