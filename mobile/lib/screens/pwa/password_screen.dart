import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../widgets/pwa_ui.dart';

class PasswordScreen extends StatefulWidget {
  const PasswordScreen({super.key});
  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> {
  final current = TextEditingController(),
      password = TextEditingController(),
      repeat = TextEditingController();
  bool busy = false;
  @override
  void dispose() {
    current.dispose();
    password.dispose();
    repeat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StandalonePage(
    title: 'Изменить пароль',
    body: PageBody(
      children: [
        PwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: current,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                decoration: const InputDecoration(labelText: 'Текущий пароль'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: password,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(labelText: 'Новый пароль'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: repeat,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Повторите пароль',
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setState(() => busy = true);
                        await perform(context, () async {
                          if (current.text.isEmpty ||
                              password.text.length < 8 ||
                              password.text != repeat.text) {
                            throw const FormatException(
                              'Введите текущий пароль и совпадающие новые пароли от 8 символов',
                            );
                          }
                          await context.read<ApiClient>().post(
                            '/auth/me/change-password',
                            {
                              'current_password': current.text,
                              'new_password': password.text,
                              'confirm_password': repeat.text,
                            },
                          );
                          if (context.mounted) Navigator.pop(context);
                        }, success: 'Пароль изменён');
                        if (mounted) setState(() => busy = false);
                      },
                child: Text(busy ? 'Сохраняем…' : 'Сохранить пароль'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
