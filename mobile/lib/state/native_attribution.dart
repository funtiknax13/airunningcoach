import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';

/// Optional campaign attribution, independent from login and app JWT storage.
class NativeAttribution {
  NativeAttribution({DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  static final instance = NativeAttribution();
  final DateTime Function() clock;
  Map<String, String> _pending = {};
  DateTime? _pendingAt;
  static const fields = [
    'utm_source',
    'utm_medium',
    'utm_campaign',
    'utm_content',
  ];
  static final format = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$');

  void capture(Uri uri) {
    if (!(uri.scheme == 'airunningcoach' && uri.host == 'register') &&
        !(uri.scheme == 'https' && uri.host == 'airunningcoach.pro')) {
      return;
    }
    final values = <String, String>{};
    for (final key in fields) {
      final value = uri.queryParameters[key];
      if (value != null && format.hasMatch(value)) values[key] = value;
    }
    if (values.containsKey('utm_source') &&
        (_pendingAt == null ||
            clock().difference(_pendingAt!) >= const Duration(days: 30))) {
      _pending = values;
      _pendingAt = clock();
    }
  }

  Future<bool> allowed() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(
            'analytics_allowed',
          ) ==
          true;
    } catch (_) {
      return false;
    }
  }

  Future<void> setAllowed(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('analytics_allowed', value);
    if (!value) {
      await prefs.remove('analytics_native_touch');
      await prefs.remove('analytics_native_session');
    }
  }

  Future<Map<String, String>> track(
    ApiClient client, {
    bool registration = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('analytics_allowed') != true) {
        return {'attribution_status': 'native_unknown'};
      }
      if (_pendingAt != null &&
          clock().difference(_pendingAt!) >= const Duration(days: 30)) {
        _pending = {};
      }
      final at = clock().millisecondsSinceEpoch;
      Map<String, dynamic> read(String key) {
        try {
          return Map<String, dynamic>.from(
            jsonDecode(prefs.getString(key) ?? '{}') as Map,
          );
        } catch (_) {
          return {};
        }
      }

      var touch = read('analytics_native_touch');
      final touchAt = touch['at'] as int?;
      if (touchAt == null ||
          touchAt > at ||
          at - touchAt >= const Duration(days: 30).inMilliseconds) {
        touch = {'at': at, 'values': _pending};
        if (_pending.isNotEmpty) {
          await prefs.setString('analytics_native_touch', jsonEncode(touch));
        }
      }
      final values = <String, String>{};
      if (touch['values'] is Map) {
        for (final key in fields) {
          final value = (touch['values'] as Map)[key];
          if (value is String && format.hasMatch(value)) values[key] = value;
        }
      }
      var session = read('analytics_native_session');
      final sessionAt = session['at'] as int?;
      if (sessionAt == null ||
          sessionAt > at ||
          at - sessionAt >= const Duration(minutes: 30).inMilliseconds) {
        final random = Random.secure();
        session = {
          'at': at,
          'key': List.generate(
            16,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join(),
          'sent': <String, dynamic>{},
        };
      }
      final sent = Map<String, dynamic>.from(session['sent'] as Map? ?? {});
      for (final kind in [
        if (_pending.isNotEmpty) 'campaign_landing',
        if (registration) 'registration_started',
      ]) {
        if (sent[kind] == true) continue;
        try {
          final result = await client.request(
            '/analytics/traffic',
            method: 'POST',
            timeout: const Duration(milliseconds: 1500),
            body: {
              'event': kind,
              'session_key': session['key'],
              'storage_allowed': true,
              ...values,
            },
          );
          if (result is Map && result['accepted'] == true) sent[kind] = true;
        } catch (_) {
          /* Optional telemetry must never prevent authentication. */
        }
      }
      session['sent'] = sent;
      await prefs.setString('analytics_native_session', jsonEncode(session));
      return {
        ...values,
        'analytics_session': session['key'] as String,
        'attribution_status': values.containsKey('utm_source')
            ? 'tagged'
            : 'unknown',
      };
    } catch (_) {
      return {'attribution_status': 'storage_unavailable'};
    }
  }
}
