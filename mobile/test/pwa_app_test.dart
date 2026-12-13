import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

import 'package:airunningcoach_mobile/api/api_client.dart';
import 'package:airunningcoach_mobile/api/auth_api.dart';
import 'package:airunningcoach_mobile/main.dart';
import 'package:airunningcoach_mobile/state/app_settings.dart';
import 'package:airunningcoach_mobile/state/auth_state.dart';
import 'package:airunningcoach_mobile/state/coach_store.dart';
import 'package:airunningcoach_mobile/widgets/pwa_ui.dart';

class BackendFixture {
  final calls = <String>[];
  final now = DateTime.now();
  bool confirmed = false;
  Map<String, dynamic> get user => {
    'id': 1,
    'email': 'runner@example.com',
    'name': 'Алексей',
    'onboarding_completed': true,
    'is_premium': true,
    'premium_until': null,
    'fitness_level': 'intermediate',
    'running_goal': '10k',
    'training_days': 4,
    'gender': 'male',
    'weekly_km': 25,
    'easy_pace_min_km': 6.5,
  };
  List<Map<String, dynamic>> get workouts => [
    for (var i = 0; i < 7; i++)
      {
        'id': i + 1,
        'planned_date': monday(now).add(Duration(days: i)).toIso8601String(),
        'workout_type': i.isEven ? 'easy' : 'rest',
        'description': i.isEven
            ? 'Спокойный бег в разговорном темпе'
            : 'Восстановление',
        'distance_km': i.isEven ? 5 : null,
        'duration_min': i.isEven ? 32.5 : null,
        'target_pace_min_km': i.isEven ? 6.5 : null,
        'completion_status': 'none',
        'plan_structure': null,
        'plan_source': 'ai',
      },
  ];
  List<Map<String, dynamic>> get activities => [
    {
      'id': 1,
      'date': now.subtract(const Duration(days: 1)).toIso8601String(),
      'activity_type': 'run',
      'distance_km': 5.4,
      'duration_min': 34,
      'pace_min_per_km': 34 / 5.4,
      'avg_heart_rate': 152,
      'elevation_gain': 137,
      'notes': 'Утренняя пробежка',
    },
  ];
  List<Map<String, dynamic>> get goals => [
    {
      'id': 1,
      'goal_type': '10k',
      'description': 'Десятка без остановок',
      'is_active': true,
      'is_achieved': false,
      'target_distance_km': 10,
      'target_time_min': 60,
      'target_date': now.add(const Duration(days: 35)).toIso8601String(),
    },
  ];
  List<Map<String, dynamic>> get messages => [
    {
      'id': 1,
      'role': 'user',
      'content': 'Согласуй неделю',
      'created_at': now.toIso8601String(),
    },
    {
      'id': 2,
      'role': 'ai',
      'content': 'Подготовил предложение на неделю. Проверь календарь.',
      'context_type': confirmed ? 'plan_proposal_confirmed' : 'plan_proposal',
      'plan_draft': {
        'agent_version': 1,
        'start': monday(now).toIso8601String(),
        'days': 7,
        'workouts': workouts,
        'source': 'ai',
      },
      'created_at': now.toIso8601String(),
    },
  ];
  late final api = ApiClient(
    baseUrl: 'https://test.example/api',
    transport: MockClient((req) async {
      final path = req.url.path.replaceFirst('/api', '');
      calls.add('${req.method} $path');
      dynamic result;
      if (path == '/auth/me') {
        result = user;
      } else if (path == '/activities/stats') {
        result = {
          'period': 'Декабрь 2026',
          'total_distance_km': 23.8,
          'total_time_min': 153,
          'average_pace_min_km': 6.4,
          'activities_count': 4,
          'distance_delta': 4,
        };
      } else if (path == '/activities') {
        result = activities;
      } else if (path == '/activities/1') {
        result = activities.first;
      } else if (path == '/activities/1/detail') {
        result = {
          ...activities.first,
          'track_points': [],
          'analysis': {},
          'splits': [],
          'laps': [],
        };
      } else if (path == '/goals') {
        result = goals;
      } else if (path == '/training/workouts') {
        result = workouts;
      } else if (path == '/training/plans/status') {
        result = {'status': 'idle'};
      } else if (path == '/ai-insights/dashboard') {
        result = {
          'ai_insights': ['Хороший ритм подготовки. Сохраняйте лёгкий темп.'],
        };
      } else if (path == '/auth/me/limits') {
        result = {
          'chat': {'limit': 50, 'used': 3},
          'plan': {'limit': 10, 'used': 1},
        };
      } else if (path == '/chat/history') {
        result = messages;
      } else if (path == '/chat/plans/confirm') {
        expect(jsonDecode(req.body)['message_id'], 2);
        confirmed = true;
        result = {
          'id': 3,
          'role': 'ai',
          'content': 'План сохранён',
          'context_type': 'plan_generated',
          'created_at': now.toIso8601String(),
        };
      } else if (path == '/chat/message') {
        result = {
          'id': 4,
          'role': 'ai',
          'content': 'Продолжаем подготовку.',
          'context_type': 'general',
          'created_at': now.toIso8601String(),
        };
      } else if (path.endsWith('unread-count') ||
          path.endsWith('unseen-count') ||
          path.endsWith('mark-read') ||
          path.endsWith('mark-seen')) {
        result = {'count': 0};
      } else if (path == '/achievements') {
        result = {
          'gender_required': false,
          'personal_records': [],
          'badges': [],
        };
      } else if (path == '/support/tickets') {
        result = [];
      } else {
        return http.Response(
          jsonEncode({'detail': 'Unknown test endpoint: $path'}),
          404,
        );
      }
      return http.Response(
        jsonEncode(result),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );
}

Future<AppSettings> mountApp(
  WidgetTester tester,
  BackendFixture backend, {
  Size size = const Size(390, 844),
  bool dark = false,
  GlobalKey? capture,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  SharedPreferences.setMockInitialValues({'dark_theme': dark});
  FlutterSecureStorage.setMockInitialValues({'auth_token': 'fixture-token'});
  await initializeDateFormatting('ru');
  await initializeDateFormatting('en');
  final settings = AppSettings();
  await tester.runAsync(settings.load);
  // Load the bundled font for inspection screenshots; no Google Fonts request.
  await tester.runAsync(() async {
    final loader = FontLoader('PlusJakartaSans')
      ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'));
    await loader.load();
    final fallback = FontLoader('NotoSans')
      ..addFont(rootBundle.load('assets/fonts/NotoSans.ttf'));
    await fallback.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  await tester.pumpWidget(
    RepaintBoundary(
      key: capture,
      child: AiRunningCoachApp(settings: settings, api: backend.api),
    ),
  );
  await tester.pumpAndSettle();
  return settings;
}

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
  await tester.pump();
}

void main() {
  testWidgets(
    'PWA six-tab navigation is native and has no overflow on a small phone',
    (tester) async {
      final backend = BackendFixture();
      await mountApp(tester, backend, size: const Size(320, 640));
      for (final section in [
        'dashboard',
        'activities',
        'training',
        'goals',
        'achievements',
        'coach',
      ]) {
        expect(find.byKey(ValueKey('nav-$section')), findsOneWidget);
        await tester.tap(find.byKey(ValueKey('nav-$section')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: section);
      }
      await unmount(tester);
    },
  );

  testWidgets(
    'chat confirms the displayed draft without generating another plan',
    (tester) async {
      final backend = BackendFixture();
      final settings = await mountApp(tester, backend);
      await tester.tap(find.byKey(const ValueKey('nav-coach')));
      await tester.pumpAndSettle();
      final confirm = find.text(settings.t('chat.confirmWeek'));
      await Scrollable.ensureVisible(tester.element(confirm), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(backend.confirmed, isTrue);
      expect(
        backend.calls.where((s) => s == 'POST /chat/plans/confirm').length,
        1,
      );
      expect(backend.calls.any((s) => s.contains('/plans/generate')), isFalse);
      expect(find.text('План сохранён'), findsWidgets);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );

  testWidgets(
    'profile opens from shared menu and dark theme preserves the shell',
    (tester) async {
      final backend = BackendFixture();
      final settings = await mountApp(tester, backend);
      await settings.toggleTheme();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Меню'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Алексей'));
      await tester.pumpAndSettle();
      expect(find.text('Основные данные'), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );

  testWidgets('dashboard captures light and dark native renders', (
    tester,
  ) async {
    for (final dark in [false, true]) {
      final key = GlobalKey(), backend = BackendFixture();
      await mountApp(tester, backend, dark: dark, capture: key);
      expect(tester.takeException(), isNull);
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final directory = Directory('build/previews')
          ..createSync(recursive: true);
        File('${directory.path}/dashboard-${dark ? 'dark' : 'light'}.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await unmount(tester);
    }
  });

  test('ALTCHA solution matches the existing server protocol', () {
    const salt = 'test?expires=9999999999';
    final encoded = solveChallenge({
      'algorithm': 'SHA-256',
      'salt': salt,
      'challenge': sha256.convert(utf8.encode('${salt}7')).toString(),
      'signature': 'signed',
      'maxnumber': 10,
    });
    final solution = jsonDecode(utf8.decode(base64Decode(encoded)));
    expect(solution['number'], 7);
    expect(solution['signature'], 'signed');
  });

  testWidgets('workout metadata displays server pace and HR ranges', (
    tester,
  ) async {
    final backend = BackendFixture();
    await mountApp(tester, backend);
    final store = tester
        .element(find.byKey(const ValueKey('nav-dashboard')))
        .read<CoachStore>();
    final today = store.workouts.firstWhere(
      (w) => w['planned_date'].toString().startsWith(dayKey(DateTime.now())),
    );
    today['workout_type'] = 'easy';
    today['plan_structure'] = {
      'version': 2,
      'resolved': {
        'distance_km': 5,
        'duration_min': 32.5,
        'hr_confidence': 'medium',
        'segments': [
          {
            'kind': 'run',
            'zone': 'easy',
            'distance_km': 5,
            'pace': [6.0, 7.0],
            'hr': [140, 155],
          },
        ],
      },
    };
    store.changed();
    await tester.pumpAndSettle();
    expect(find.text('6:00–7:00/км'), findsWidgets);
    expect(find.text('♥ 140–155'), findsWidgets);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  test('PWA duration and pace inputs preserve minutes and seconds', () {
    expect(parseDuration('34:20'), closeTo(34 + 20 / 60, .0001));
    expect(parseDuration('1:05:30'), 65.5);
    expect(parseDuration('34,5'), 34.5);
    expect(parseDuration('1:90'), isNull);
    expect(parsePace('6:30'), 6.5);
    expect(parsePace('6:99'), isNull);
    expect(durationInput(65.5), '1:05:30');
  });

  testWidgets('goal editor opens and cancels without losing navigation', (
    tester,
  ) async {
    final backend = BackendFixture();
    await mountApp(tester, backend);
    await tester.tap(find.byKey(const ValueKey('nav-goals')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить цель'));
    await tester.pumpAndSettle();
    expect(find.text('Новая цель'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('nav-coach')), findsOneWidget);
    await unmount(tester);
  });

  test(
    'restoring a session keeps encrypted token when the network is unavailable',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({'auth_token': 'keep-me'});
      final api = ApiClient(
        transport: MockClient(
          (_) async => throw http.ClientException('offline'),
        ),
      );
      final auth = AuthState(api);
      await auth.restore();
      expect(auth.status, AuthStatus.offline);
      expect(
        await const FlutterSecureStorage().read(key: 'auth_token'),
        'keep-me',
      );
      auth.dispose();
      api.close();
    },
  );

  test('expired session clears the encrypted token', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'expired'});
    final api = ApiClient(
      transport: MockClient(
        (_) async => http.Response('{"detail":"expired"}', 401),
      ),
    );
    final auth = AuthState(api);
    await auth.restore();
    expect(auth.status, AuthStatus.signedOut);
    expect(await const FlutterSecureStorage().read(key: 'auth_token'), isNull);
    auth.dispose();
    api.close();
  });
  test(
    'a late 401 from an old session cannot log out the new session',
    () async {
      final pending = Completer<http.Response>();
      final started = Completer<void>();
      final api = ApiClient(
        transport: MockClient((_) {
          started.complete();
          return pending.future;
        }),
      );
      var signouts = 0;
      api.onUnauthorized = () => signouts++;
      api.setToken('old-session');
      final request = api.get('/auth/me');
      await started.future;
      api.setToken('new-session');
      pending.complete(http.Response('{"detail":"expired"}', 401));
      await expectLater(request, throwsA(isA<ApiException>()));
      expect(signouts, 0);
      api.close();
    },
  );
}
