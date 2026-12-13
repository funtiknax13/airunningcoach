import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:airunningcoach_mobile/api/api_client.dart';
import 'package:airunningcoach_mobile/api/google_identity.dart';
import 'package:airunningcoach_mobile/state/auth_state.dart';

class FakeIdentity implements GoogleIdentityProvider {
  String? proof = 'verified-by-server-google-token';
  String? audience;
  int signOuts = 0;
  Completer<String?>? pending;
  @override
  bool get supported => true;
  @override
  Future<String?> authenticate(String serverClientId) async {
    audience = serverClientId;
    return pending == null ? proof : await pending!.future;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeIdentity identity;
  late AuthState auth;
  late ApiClient api;
  late List<http.Request> requests;
  var linked = false;
  var rejected = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    identity = FakeIdentity();
    requests = [];
    linked = false;
    rejected = false;
    api = ApiClient(
      baseUrl: 'https://test.example',
      transport: MockClient((req) async {
        requests.add(req);
        Object data;
        var status = 200;
        switch (req.url.path) {
          case '/auth/google/mobile/config':
            data = {'enabled': true, 'server_client_id': 'public-web-client'};
          case '/auth/google/mobile':
            data = rejected
                ? {'detail': 'Invalid Google token'}
                : {'access_token': 'application-jwt'};
            status = rejected ? 401 : 200;
          case '/auth/google/mobile/link':
            if (rejected) {
              return http.Response(
                jsonEncode({'detail': 'Invalid Google token'}),
                400,
              );
            }
            linked = true;
            data = {
              'id': 42,
              'email': 'runner@gmail.com',
              'google_linked': true,
              'onboarding_completed': true,
            };
          case '/auth/me':
            expect(req.headers['Authorization'], 'Bearer application-jwt');
            data = {
              'id': 42,
              'email': 'runner@gmail.com',
              'google_linked': linked,
              'onboarding_completed': true,
            };
          default:
            throw StateError('Unexpected endpoint: ${req.url.path}');
        }
        return http.Response(jsonEncode(data), status);
      }),
    );
    auth = AuthState(api, googleIdentity: identity);
  });
  tearDown(() {
    auth.dispose();
    api.close();
  });

  test(
    'native proof becomes an app JWT and preserves existing identity',
    () async {
      expect(await auth.loginWithGoogle(), isTrue);
      expect(identity.audience, 'public-web-client');
      expect(auth.user?.id, 42);
      expect(auth.user?.onboarded, isTrue);
      expect(auth.status, AuthStatus.signedIn);
      final request = requests.singleWhere(
        (r) => r.url.path == '/auth/google/mobile',
      );
      expect(jsonDecode(request.body)['id_token'], identity.proof);
      expect(
        await const FlutterSecureStorage().read(key: 'auth_token'),
        'application-jwt',
      );
      expect(
        requests.any(
          (r) => r.url.path.contains('altcha') || r.url.path == '/auth/login',
        ),
        isFalse,
      );
      await auth.logout();
      expect(identity.signOuts, 1);
      expect(
        await const FlutterSecureStorage().read(key: 'auth_token'),
        isNull,
      );
    },
  );

  test(
    'canceling account picker does not send proof or show an error',
    () async {
      await auth.restore();
      identity.proof = null;
      expect(await auth.loginWithGoogle(), isFalse);
      expect(auth.error, isNull);
      expect(auth.status, AuthStatus.signedOut);
      expect(requests.length, 1); // Public configuration only.
      expect(
        await const FlutterSecureStorage().read(key: 'auth_token'),
        isNull,
      );
    },
  );

  test('rejected Google token never becomes a stored session', () async {
    rejected = true;
    expect(await auth.loginWithGoogle(), isFalse);
    expect(auth.error, 'Invalid Google token');
    expect(await const FlutterSecureStorage().read(key: 'auth_token'), isNull);
    expect(requests.any((r) => r.url.path == '/auth/me'), isFalse);
  });

  test(
    'linking updates current profile without replacing application session',
    () async {
      await auth.loginWithGoogle();
      expect(await auth.linkGoogle(), isTrue);
      expect(auth.user?.profile['google_linked'], isTrue);
      expect(auth.user?.id, 42);
      expect(
        await const FlutterSecureStorage().read(key: 'auth_token'),
        'application-jwt',
      );
    },
  );

  test('invalid linking proof preserves valid application session', () async {
    await auth.loginWithGoogle();
    rejected = true;
    expect(await auth.linkGoogle(), isFalse);
    expect(auth.status, AuthStatus.signedIn);
    expect(auth.user?.id, 42);
    expect(
      await const FlutterSecureStorage().read(key: 'auth_token'),
      'application-jwt',
    );
  });

  test(
    'logout while Google picker is open prevents binding after logout',
    () async {
      await auth.loginWithGoogle();
      identity.pending = Completer<String?>();
      final result = auth.linkGoogle();
      await Future<void>.delayed(Duration.zero);
      await auth.logout();
      identity.pending!.complete(identity.proof);
      expect(await result, isFalse);
      expect(
        requests.any((r) => r.url.path == '/auth/google/mobile/link'),
        isFalse,
      );
    },
  );
}
