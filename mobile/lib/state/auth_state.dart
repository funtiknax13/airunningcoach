import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../api/auth_api.dart';
import '../models/user.dart';
import '../api/google_identity.dart';

enum AuthStatus { unknown, signedOut, signedIn, offline }

class AuthState extends ChangeNotifier {
  AuthState(
    this.client, {
    FlutterSecureStorage? storage,
    GoogleIdentityProvider? googleIdentity,
  }) : authApi = AuthApi(client),
       _googleIdentity = googleIdentity ?? NativeGoogleIdentity(),
       _storage = storage ?? const FlutterSecureStorage() {
    client.onUnauthorized = () {
      logout();
    };
  }
  final ApiClient client;
  final AuthApi authApi;
  final FlutterSecureStorage _storage;
  final GoogleIdentityProvider _googleIdentity;
  bool get googleSupported => _googleIdentity.supported;
  AuthStatus status = AuthStatus.unknown;
  AppUser? user;
  String? error;
  Future<void> restore() async {
    error = null;
    status = AuthStatus.unknown;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      var token = await _storage.read(key: 'auth_token');
      // One-time migration of the old tools prototype's session.
      token ??= prefs.getString('auth_token');
      if (token == null) {
        status = AuthStatus.signedOut;
      } else {
        await _storage.write(key: 'auth_token', value: token);
        await prefs.remove('auth_token');
        client.setToken(token);
        user = await authApi.me();
        status = AuthStatus.signedIn;
      }
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        await logout();
        return;
      }
      error = e.message;
      status = AuthStatus.offline;
    } catch (e) {
      error = e.toString();
      status = AuthStatus.offline;
    }
    notifyListeners();
  }

  Future<bool> login(String email, String password) async {
    error = null;
    try {
      final token = await authApi.login(email, password);
      await _acceptToken(token);
      return true;
    } catch (e) {
      client.setToken(null);
      error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<void> _acceptToken(String token) async {
    client.setToken(token);
    final loaded = await authApi.me();
    await _storage.write(key: 'auth_token', value: token);
    user = loaded;
    status = AuthStatus.signedIn;
    notifyListeners();
  }

  Future<bool> loginWithGoogle({bool registration = false}) async {
    error = null;
    try {
      final idToken = await _googleIdentity.authenticate(
        await authApi.googleClientId(),
      );
      if (idToken == null) return false;
      await _acceptToken(
        await authApi.googleLogin(idToken, registration: registration),
      );
      return true;
    } catch (e) {
      client.setToken(null);
      error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> linkGoogle() async {
    error = null;
    final id = user?.id;
    if (status != AuthStatus.signedIn || id == null) return false;
    try {
      final idToken = await _googleIdentity.authenticate(
        await authApi.googleClientId(),
      );
      if (idToken == null) return false;
      if (status != AuthStatus.signedIn || user?.id != id) return false;
      final linked = await authApi.linkGoogle(idToken);
      if (status != AuthStatus.signedIn || user?.id != id) return false;
      user = linked;
      notifyListeners();
      return true;
    } catch (e) {
      error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> register(String email, String password, String name) async {
    error = null;
    try {
      await authApi.register(email: email, password: password, name: name);
      return true;
    } catch (e) {
      error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<void> reload() async {
    final id = user?.id;
    final fresh = await authApi.me();
    if (status != AuthStatus.signedIn || user?.id != id) return;
    user = fresh;
    notifyListeners();
  }

  Future<void> update(Map<String, dynamic> values) async {
    final id = user?.id;
    final fresh = AppUser.fromJson(
      Map<String, dynamic>.from(await client.patch('/auth/me', values) as Map),
    );
    if (status != AuthStatus.signedIn || user?.id != id) return;
    user = fresh;
    notifyListeners();
  }

  Future<void> logout() async {
    client.setToken(null);
    user = null;
    status = AuthStatus.signedOut;
    error = null;
    notifyListeners();
    await _storage.delete(key: 'auth_token');
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await _googleIdentity.signOut();
  }

  @override
  void dispose() {
    client.onUnauthorized = null;
    super.dispose();
  }
}
