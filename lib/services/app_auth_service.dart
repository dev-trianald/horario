class AppUser {
  const AppUser({
    required this.uid,
    this.email,
    this.displayName,
  });

  final String uid;
  final String? email;
  final String? displayName;
}

class AppAuthException implements Exception {
  const AppAuthException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

abstract interface class AppAuthService {
  AppUser? get currentUser;

  Stream<AppUser?> authStateChanges();

  Future<AppUser> signInWithEmailAndPassword(String email, String password);

  Future<AppUser> createUserWithEmailAndPassword(String email, String password);

  Future<AppUser> signInWithGoogle();

  Future<GoogleIdentityTokens> authorizeGoogleCalendar();

  Future<void> signOut();

  Future<String> getIdToken();
}

class GoogleIdentityTokens {
  const GoogleIdentityTokens({
    required this.idToken,
    required this.accessToken,
    required this.email,
  });

  final String idToken;
  final String accessToken;
  final String email;
}
