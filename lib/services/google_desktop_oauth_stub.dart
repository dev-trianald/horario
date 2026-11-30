import 'app_auth_service.dart';
import 'google_oauth_client.dart';

class GoogleDesktopOAuth implements GoogleOAuthClient {
  @override
  Future<GoogleIdentityTokens> authorize({
    required String clientId,
    required List<String> scopes,
  }) {
    throw UnsupportedError('Google OAuth de escritorio no está disponible.');
  }
}
