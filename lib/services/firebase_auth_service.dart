import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

import 'app_auth_service.dart';

class FirebaseAuthService implements AppAuthService {
  FirebaseAuthService(this._auth);

  final FirebaseAuth _auth;

  @override
  AppUser? get currentUser => _mapUser(_auth.currentUser);

  @override
  Stream<AppUser?> authStateChanges() => _auth.authStateChanges().map(_mapUser);

  @override
  Future<AppUser> signInWithEmailAndPassword(
      String email, String password) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      return _requireUser(credential.user);
    } on FirebaseAuthException catch (error) {
      throw AppAuthException(error.code, error.message ?? error.code);
    }
  }

  @override
  Future<AppUser> createUserWithEmailAndPassword(
      String email, String password) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      return _requireUser(credential.user);
    } on FirebaseAuthException catch (error) {
      throw AppAuthException(error.code, error.message ?? error.code);
    }
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    try {
      final credential = kIsWeb
          ? await _auth.signInWithPopup(GoogleAuthProvider())
          : await _signInGoogleNative();
      return _requireUser(credential.user);
    } on FirebaseAuthException catch (error) {
      throw AppAuthException(error.code, error.message ?? error.code);
    }
  }

  @override
  Future<GoogleIdentityTokens> authorizeGoogleCalendar() async {
    final googleSignIn = GoogleSignIn(
      scopes: const [
        'email',
        'https://www.googleapis.com/auth/calendar.events',
      ],
      serverClientId:
          '470468226376-o007efsf7me1b2vrodcqb9kh3mf0tgvm.apps.googleusercontent.com',
    );
    final account = await googleSignIn.signIn();
    if (account == null) {
      throw const AppAuthException('cancelled', 'Inicio de sesión cancelado.');
    }
    final authentication = await account.authentication;
    final accessToken = authentication.accessToken;
    final idToken = authentication.idToken;
    if (accessToken == null || idToken == null) {
      throw const AppAuthException(
        'missing-google-token',
        'Google no devolvió los permisos necesarios para Calendar.',
      );
    }
    return GoogleIdentityTokens(
      idToken: idToken,
      accessToken: accessToken,
      email: account.email,
    );
  }

  Future<UserCredential> _signInGoogleNative() async {
    final googleSignIn = GoogleSignIn(
      scopes: const ['email'],
      serverClientId:
          '470468226376-o007efsf7me1b2vrodcqb9kh3mf0tgvm.apps.googleusercontent.com',
    );
    final account = await googleSignIn.signIn();
    if (account == null) {
      throw const AppAuthException('cancelled', 'Inicio de sesión cancelado.');
    }
    final authentication = await account.authentication;
    final idToken = authentication.idToken;
    if (idToken == null) {
      throw const AppAuthException(
        'missing-google-token',
        'Google no devolvió un token de acceso.',
      );
    }
    return _auth.signInWithCredential(
      GoogleAuthProvider.credential(
        idToken: idToken,
        accessToken: authentication.accessToken,
      ),
    );
  }

  @override
  Future<void> signOut() => _auth.signOut();

  @override
  Future<String> getIdToken() async {
    final token = await _auth.currentUser?.getIdToken();
    if (token == null || token.isEmpty) {
      throw const AppAuthException('unauthenticated', 'Inicia sesión primero.');
    }
    return token;
  }

  AppUser _requireUser(User? user) {
    if (user == null) {
      throw const AppAuthException(
        'missing-user',
        'Firebase no devolvió los datos de la cuenta.',
      );
    }
    return _mapUser(user)!;
  }

  AppUser? _mapUser(User? user) => user == null
      ? null
      : AppUser(
          uid: user.uid,
          email: user.email,
          displayName: user.displayName,
        );
}
