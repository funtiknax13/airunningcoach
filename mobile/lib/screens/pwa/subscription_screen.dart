import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../state/auth_state.dart';
import '../../state/coach_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});
  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  String selected = 'month';
  bool paying = false;
  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthState>().user,
        store = context.watch<CoachStore>(),
        c = colorsOf(context);
    return StandalonePage(
      title: 'Подписка',
      body: PageBody(
        refresh: () async {
          await context.read<AuthState>().reload();
          await store.loadLimits();
        },
        children: [
          PwaCard(
            title: user?.premiumActive == true
                ? 'Premium активен'
                : 'Ваш тариф: Basic',
            icon: Icons.workspace_premium_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (user?.premiumUntil != null)
                  Text(
                    'До ${fmtDate(context, user!.premiumUntil!.toIso8601String())}',
                  ),
                const SizedBox(height: 12),
                const Text(
                  'Больше общения с тренером, планирование на месяц и расширенные возможности подготовки.',
                ),
              ],
            ),
          ),
          for (final p in [
            ('month', '1 месяц', '490 ₽', '/ мес'),
            ('quarter', '3 месяца', '1 323 ₽', '/ 3 мес'),
            ('year', '1 год', '4 116 ₽', '/ год'),
          ])
            InkWell(
              onTap: paying ? null : () => setState(() => selected = p.$1),
              child: PwaCard(
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Icon(
                        selected == p.$1
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: selected == p.$1 ? c.brand : c.text3,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        p.$2,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      p.$3,
                      style: TextStyle(
                        fontSize: 22,
                        color: c.brand,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      ' ${p.$4}',
                      style: TextStyle(fontSize: 10, color: c.text3),
                    ),
                  ],
                ),
              ),
            ),
          FilledButton(
            onPressed: paying
                ? null
                : () async {
                    setState(() => paying = true);
                    await perform(context, () async {
                      final result = object(
                        await store.api.post('/payments/create', {
                          'plan': selected,
                        }),
                      );
                      final uri = Uri.tryParse(
                        result['confirmation_url']?.toString() ?? '',
                      );
                      if (uri == null || uri.scheme != 'https') {
                        throw StateError('Не удалось получить ссылку оплаты');
                      }
                      if (!await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      )) {
                        throw StateError('Не удалось открыть оплату');
                      }
                    });
                    if (mounted) setState(() => paying = false);
                  },
            child: Text(paying ? 'Подготовка оплаты…' : 'Перейти к оплате'),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => perform(context, () async {
              await context.read<AuthState>().reload();
              await store.loadLimits();
            }, success: 'Статус подписки обновлён'),
            child: const Text('Обновить статус после оплаты'),
          ),
          if (store.limits.isNotEmpty)
            PwaCard(
              title: 'Лимиты тарифа',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Чат: ${object(store.limits['chat'])['limit']}'),
                  Text('Планы: ${object(store.limits['plan'])['limit']}'),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
