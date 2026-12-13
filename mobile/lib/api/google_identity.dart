import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../config/google_client_config.dart';

abstract class GoogleIdentityProvider {
  bool get supported;
  Future<String?> authenticate(String serverClientId);
  Future<void> signOut();
}

class GoogleIdentityError implements Exception {
  const GoogleIdentityError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A process-wide GoogleSignIn singleton must be initialized exactly once.
class NativeGoogleIdentity implements GoogleIdentityProvider {
  static Future<void>? _initialization;
  static String? _serverId;
  @override
  bool get supported =>
      !kIsWeb &&
      [
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      ].contains(defaultTargetPlatform);

  @override
  Future<String?> authenticate(String serverClientId) async {
    if (!supported) {
      throw const GoogleIdentityError(
        'Google-вход доступен в приложении Android или iOS',
      );
    }
    final apple =
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    const iosId = String.fromEnvironment(
      'GOOGLE_IOS_CLIENT_ID',
      defaultValue: compiledGoogleIosClientId,
    );
    if (apple && iosId.isEmpty) {
      throw const GoogleIdentityError(
        'Google-вход для этой сборки iOS ещё не настроен',
      );
    }
    if (_serverId != null && _serverId != serverClientId) {
      throw const GoogleIdentityError(
        'Настройки Google-входа изменились. Перезапустите приложение',
      );
    }
    try {
      if (_initialization == null) {
        _serverId = serverClientId;
        _initialization = GoogleSignIn.instance.initialize(
          clientId: apple ? iosId : null,
          serverClientId: serverClientId,
        );
      }
      await _initialization;
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw const GoogleIdentityError(
          'Google-вход недоступен на этом устройстве',
        );
      }
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      if (token == null || token.isEmpty) {
        throw const GoogleIdentityError(
          'Google не вернул данные для входа. Попробуйте ещё раз',
        );
      }
      return token;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      if ([
        GoogleSignInExceptionCode.clientConfigurationError,
        GoogleSignInExceptionCode.providerConfigurationError,
      ].contains(e.code)) {
        throw const GoogleIdentityError(
          'Google-вход для этой сборки ещё не настроен. Обратитесь в поддержку',
        );
      }
      throw const GoogleIdentityError(
        'Не удалось войти через Google. Проверьте подключение и попробуйте ещё раз',
      );
    }
  }

  @override
  Future<void> signOut() async {
    if (_initialization == null) return;
    try {
      await _initialization;
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      /* App logout must not depend on Google being reachable. */
    }
  }
}
