import 'app_auth_service.dart';

abstract interface class GoogleOAuthClient {
  Future<GoogleIdentityTokens> authorize({
    required String clientId,
    required List<String> scopes,
  });
}
