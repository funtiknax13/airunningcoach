import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_client.dart';
import '../../state/app_settings.dart';
import '../../state/auth_state.dart';
import '../../state/native_attribution.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';
import '../tools_home_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(),
      repeat = TextEditingController();
  String mode = 'login';
  bool busy = false, consent = false;
  bool analyticsAllowed = false;
  @override
  void initState() {
    super.initState();
    NativeAttribution.instance.allowed().then((value) {
      if (mounted) setState(() => analyticsAllowed = value);
    });
  }

  String? notice, error;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    name.dispose();
    repeat.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    if (email.text.trim().isEmpty ||
        (mode != 'forgot' && password.text.isEmpty)) {
      setState(() => error = 'Заполните обязательные поля');
      return;
    }
    if (mode == 'register' &&
        (!consent ||
            password.text != repeat.text ||
            password.text.length < 8 ||
            name.text.trim().isEmpty)) {
      setState(
        () => error =
            'Укажите имя, совпадающие пароли от 8 символов и примите условия',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    final auth = context.read<AuthState>();
    try {
      if (mode == 'forgot') {
        await context.read<ApiClient>().post('/auth/forgot-password', {
          'email': email.text.trim(),
          'lang': context.read<AppSettings>().language,
        });
        if (mounted) {
          setState(
            () => notice =
                'Если аккаунт существует, письмо отправлено. Проверьте почту.',
          );
        }
      } else if (mode == 'register') {
        final ok = await auth.register(email.text, password.text, name.text);
        if (mounted) {
          setState(() {
            if (ok) {
              mode = 'login';
              notice = 'Подтвердите адрес по ссылке в письме, затем войдите.';
            } else {
              error = auth.error;
            }
          });
        }
      } else {
        final ok = await auth.login(email.text, password.text);
        if (mounted && !ok) setState(() => error = auth.error);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = colorsOf(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Column(
                children: [
                  Image.asset('assets/images/logo.png', width: 58, height: 58),
                  const SizedBox(height: 12),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'AI',
                          style: TextStyle(color: c.brand),
                        ),
                        const TextSpan(text: 'RunningCoach'),
                      ],
                    ),
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr(context, 'auth.tagline'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.text2, fontSize: 12),
                  ),
                  const SizedBox(height: 28),
                  PwaCard(
                    title: tr(
                      context,
                      mode == 'register'
                          ? 'auth.reg.title'
                          : mode == 'forgot'
                          ? 'auth.forgot.title'
                          : 'auth.login.title',
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (mode == 'register') ...[
                          TextField(
                            controller: name,
                            decoration: InputDecoration(
                              labelText: tr(context, 'auth.reg.name'),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        TextField(
                          controller: email,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          decoration: const InputDecoration(labelText: 'Email'),
                        ),
                        if (mode != 'forgot') ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: password,
                            obscureText: true,
                            autofillHints: const [AutofillHints.password],
                            onSubmitted: (_) => submit(),
                            decoration: InputDecoration(
                              labelText: tr(context, 'auth.pw'),
                            ),
                          ),
                        ],
                        if (mode == 'register') ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: repeat,
                            obscureText: true,
                            decoration: InputDecoration(
                              labelText: tr(context, 'auth.pwRepeat'),
                            ),
                          ),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: consent,
                            onChanged: busy
                                ? null
                                : (v) => setState(() => consent = v == true),
                            title: const Text(
                              'Принимаю условия использования и политику конфиденциальности',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                          Wrap(
                            children: [
                              TextButton(
                                onPressed: () => launchUrl(
                                  Uri.parse(
                                    'https://airunningcoach.pro/terms/',
                                  ),
                                  mode: LaunchMode.externalApplication,
                                ),
                                child: const Text('Условия'),
                              ),
                              TextButton(
                                onPressed: () => launchUrl(
                                  Uri.parse(
                                    'https://airunningcoach.pro/privacy/',
                                  ),
                                  mode: LaunchMode.externalApplication,
                                ),
                                child: const Text('Конфиденциальность'),
                              ),
                            ],
                          ),
                        ],
                        if (notice != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              notice!,
                              style: TextStyle(color: c.green),
                            ),
                          ),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(error!, style: TextStyle(color: c.red)),
                          ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: busy ? null : submit,
                          child: busy
                              ? const SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  tr(
                                    context,
                                    mode == 'register'
                                        ? 'auth.reg.btn'
                                        : mode == 'forgot'
                                        ? 'auth.forgot.btn'
                                        : 'auth.login.btn',
                                  ),
                                ),
                        ),
                        if (mode == 'login')
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    mode = 'forgot';
                                    error = null;
                                  }),
                            child: Text(tr(context, 'auth.login.forgot')),
                          ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  mode = mode == 'login' ? 'register' : 'login';
                                  error = null;
                                  notice = null;
                                }),
                          child: Text(
                            tr(
                              context,
                              mode == 'login'
                                  ? 'auth.login.regLink'
                                  : 'auth.reg.loginLink',
                            ),
                          ),
                        ),
                        if (mode == 'login')
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => perform(context, () async {
                                    await context.read<ApiClient>().post(
                                      '/auth/resend-verification',
                                      {
                                        'email': email.text.trim(),
                                        'password': password.text,
                                      },
                                    );
                                  }, success: 'Письмо отправлено'),
                            child: const Text(
                              'Отправить письмо подтверждения повторно',
                            ),
                          ),
                        if (mode != 'forgot' &&
                            context.read<AuthState>().googleSupported) ...[
                          CheckboxListTile(
                            value: analyticsAllowed,
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Разрешить аналитику источника перехода',
                              style: TextStyle(fontSize: 12),
                            ),
                            onChanged: busy
                                ? null
                                : (value) async {
                                    await NativeAttribution.instance.setAllowed(
                                      value == true,
                                    );
                                    if (mounted) {
                                      setState(
                                        () => analyticsAllowed = value == true,
                                      );
                                    }
                                  },
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Expanded(child: Divider()),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 12),
                                  child: Text(
                                    'или',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                ),
                                Expanded(child: Divider()),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('google-sign-in'),
                            onPressed: busy
                                ? null
                                : () async {
                                    setState(() {
                                      busy = true;
                                      error = null;
                                      notice = null;
                                    });
                                    final auth = context.read<AuthState>();
                                    await auth.loginWithGoogle(registration: mode == 'register');
                                    if (mounted) {
                                      setState(() {
                                        busy = false;
                                        error = auth.error;
                                      });
                                    }
                                  },
                            icon: const _GoogleIcon(),
                            label: Text(
                              mode == 'register'
                                  ? 'Зарегистрироваться через Google'
                                  : 'Войти через Google',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => openPage(
                      context,
                      ToolsHomeScreen(
                        onToggleTheme: context.read<AppSettings>().toggleTheme,
                      ),
                    ),
                    icon: const Icon(Icons.calculate_outlined),
                    label: const Text('Инструменты без регистрации'),
                  ),
                  IconButton(
                    onPressed: context.read<AppSettings>().toggleTheme,
                    icon: const Icon(Icons.brightness_6_outlined),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GoogleIcon extends StatelessWidget {
  const _GoogleIcon();
  @override
  Widget build(BuildContext context) => const Text(
    'G',
    style: TextStyle(
      fontSize: 20,
      color: Color(0xFF4285F4),
      fontWeight: FontWeight.w800,
    ),
  );
}
