import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';
import '../models/user.dart';
import '../utils/device_time.dart';
import '../state/native_attribution.dart';

String solveChallenge(Map<String, dynamic> challenge) {
  if (challenge['algorithm'] != 'SHA-256') {
    throw const FormatException('Unknown challenge algorithm');
  }
  final maximum = (challenge['maxnumber'] as num).toInt();
  if (maximum < 0 || maximum > 1000000) {
    throw const FormatException('Invalid challenge difficulty');
  }
  for (var number = 0; number <= maximum; number++) {
    if (sha256
            .convert(
              utf8.encode(challenge['salt'].toString() + number.toString()),
            )
            .toString() ==
        challenge['challenge']) {
      return base64Encode(
        utf8.encode(
          jsonEncode({
            'algorithm': challenge['algorithm'],
            'challenge': challenge['challenge'],
            'salt': challenge['salt'],
            'signature': challenge['signature'],
            'number': number,
          }),
        ),
      );
    }
  }
  throw const FormatException(
    'Не удалось пройти проверку. Попробуйте ещё раз.',
  );
}

class AuthApi {
  AuthApi(this._client);
  final ApiClient _client;
  Future<String> _captcha() async => compute(
    solveChallenge,
    Map<String, dynamic>.from(
      await _client.get('/auth/altcha/challenge') as Map,
    ),
  );
  Future<String> login(String email, String password) async {
    final res = await _client.post('/auth/login', {
      'email': email.trim(),
      'password': password,
      'altcha': await _captcha(),
    });
    return res['access_token'] as String;
  }

  Future<void> register({
    required String email,
    required String password,
    required String name,
  }) async {
    await _client.post('/auth/register', {
      'email': email.trim(),
      'password': password,
      'confirm_password': password,
      ...await NativeAttribution.instance.track(_client, registration: true),
      'name': name.trim(),
      'lang': 'ru',
      'timezone': await deviceTimezone(),
      'altcha': await _captcha(),
    });
  }

  Future<AppUser> me() async => AppUser.fromJson(
    Map<String, dynamic>.from(
      await _client.request('/auth/me', timeout: const Duration(seconds: 8))
          as Map,
    ),
  );

  Future<String> googleClientId() async {
    final dynamic config;
    try {
      config = await _client.request(
        '/auth/google/mobile/config',
        timeout: const Duration(seconds: 8),
      );
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        throw ApiException(
          503,
          'Google-вход появится после обновления сервера',
        );
      }
      rethrow;
    }
    if (config is! Map ||
        config['enabled'] != true ||
        config['server_client_id'] is! String ||
        (config['server_client_id'] as String).isEmpty) {
      throw ApiException(503, 'Google-вход пока не настроен на сервере');
    }
    return config['server_client_id'] as String;
  }

  Future<String> googleLogin(
    String idToken, {
    bool registration = false,
  }) async {
    final result = await _client.post('/auth/google/mobile', {
      'id_token': idToken,
      ...await NativeAttribution.instance.track(
        _client,
        registration: registration,
      ),
      'timezone': await deviceTimezone(),
    });
    return result['access_token'] as String;
  }

  Future<AppUser> linkGoogle(String idToken) async {
    final result = await _client.post('/auth/google/mobile/link', {
      'id_token': idToken,
    });
    return AppUser.fromJson(Map<String, dynamic>.from(result as Map));
  }
}
