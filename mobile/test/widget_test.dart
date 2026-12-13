import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:airunningcoach_mobile/api/api_client.dart';
import 'package:airunningcoach_mobile/screens/login_screen.dart';
import 'package:airunningcoach_mobile/state/auth_state.dart';

void main() {
  testWidgets('Login screen renders email/password fields', (
    WidgetTester tester,
  ) async {
    final client = ApiClient();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: client),
          ChangeNotifierProvider<AuthState>(create: (_) => AuthState(client)),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    expect(find.text('AI RunningCoach'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Войти'), findsOneWidget);
  });
}
