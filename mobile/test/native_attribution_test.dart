import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:airunningcoach_mobile/api/api_client.dart';
import 'package:airunningcoach_mobile/state/native_attribution.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final uri = Uri.parse(
    'airunningcoach://register?utm_source=threads&utm_medium=organic&utm_campaign=coach_return_202612&utm_content=qa_001&token=PRIVATE',
  );

  test('native campaign requires consent; no secret query is sent', () async {
    final calls = <Map<String, dynamic>>[];
    final api = ApiClient(
      transport: MockClient((req) async {
        calls.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response('{"accepted":true}', 200);
      }),
    );
    final attribution = NativeAttribution();
    attribution.capture(uri);
    expect(
      (await attribution.track(api))['attribution_status'],
      'native_unknown',
    );
    expect(calls, isEmpty);
    await attribution.setAllowed(true);
    final metadata = await attribution.track(api, registration: true);
    expect(metadata['utm_content'], 'qa_001');
    expect(metadata['analytics_session']?.length, 32);
    expect(calls.length, 2);
    expect(jsonEncode(calls).contains('PRIVATE'), isFalse);
    await attribution.track(api, registration: true);
    expect(calls.length, 2);
    api.close();
  });

  test('native first touch survives restart and cannot be overwritten by Google or second campaign', () async {
    final api = ApiClient(
      transport: MockClient(
        (req) async => http.Response('{"accepted":true}', 200),
      ),
    );
    var time = DateTime.utc(2026, 12, 1);
    final first = NativeAttribution(clock: () => time);
    await first.setAllowed(true);
    first.capture(uri);
    await first.track(api);
    final restart = NativeAttribution(clock: () => time);
    restart.capture(
      Uri.parse(
        'airunningcoach://register?utm_source=other&utm_content=second',
      ),
    );
    expect((await restart.track(api))['utm_content'], 'qa_001');
    restart.capture(
      Uri.parse('com.googleusercontent.apps.example://oauth?token=PRIVATE'),
    );
    expect((await restart.track(api))['utm_content'], 'qa_001');
    time = time.add(const Duration(days: 31));
    final directRestart = NativeAttribution(clock: () => time);
    expect((await directRestart.track(api))['attribution_status'], 'unknown');
    api.close();
  });

  test(
    'telemetry failure never prevents native registration metadata',
    () async {
      final api = ApiClient(
        transport: MockClient((req) async => http.Response('unavailable', 503)),
      );
      final attribution = NativeAttribution();
      await attribution.setAllowed(true);
      attribution.capture(uri);
      expect(
        (await attribution.track(api, registration: true))['utm_source'],
        'threads',
      );
      await attribution.setAllowed(false);
      expect(
        (await attribution.track(api))['attribution_status'],
        'native_unknown',
      );
      api.close();
    },
  );
}
