import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/auth_state.dart';
import '../../state/coach_store.dart';
import '../../widgets/pwa_ui.dart';
import '../../utils/device_time.dart';
import 'password_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.onboarding = false});
  final bool onboarding;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final fields = <String, TextEditingController>{};
  String? gender, level, goal;
  int days = 4;
  bool saving = false;
  int step = 0;
  @override
  void initState() {
    super.initState();
    final data = context.read<AuthState>().user?.profile ?? {};
    for (final k in [
      'name',
      'age',
      'weight',
      'height',
      'weekly_km',
      'max_hr',
      'rest_hr',
      'easy_pace_min_km',
      'timezone',
    ]) {
      fields[k] = TextEditingController(
        text: data[k]?.toString() ?? (k == 'timezone' ? 'UTC' : ''),
      );
    }
    fields['easy_pace_min_km']!.text = data['easy_pace_min_km'] == null
        ? ''
        : pace(data['easy_pace_min_km']);
    gender = data['gender']?.toString();
    level = data['fitness_level']?.toString();
    goal = data['running_goal']?.toString();
    days = number(data['training_days']).toInt().clamp(1, 7);
    if (data['training_days'] == null) days = 4;
    if (widget.onboarding &&
        (data['timezone'] == null || data['timezone'] == 'UTC')) {
      deviceTimezone().then((zone) {
        if (mounted && zone != null && fields['timezone']!.text == 'UTC') {
          fields['timezone']!.text = zone;
        }
      });
    }
  }

  @override
  void dispose() {
    for (final field in fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    if (gender == null || level == null || goal == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Выберите пол, уровень и цель')),
      );
      return;
    }
    setState(() => saving = true);
    await perform(context, () async {
      final values = <String, dynamic>{
        'gender': gender,
        'fitness_level': level,
        'running_goal': goal,
        'training_days': days,
      };
      for (final e in fields.entries) {
        if (e.key == 'weekly_km') {
          final value = double.tryParse(
            e.value.text.trim().replaceAll(',', '.'),
          );
          if (value != null && value < 0 ||
              widget.onboarding && value == null) {
            throw const FormatException(
              'Укажите текущий объём в неделю; если пока не бегаете, укажите 0',
            );
          }
        }
        if (e.key == 'easy_pace_min_km') {
          values[e.key] = e.value.text.trim().isEmpty
              ? null
              : parsePace(e.value.text);
          if (e.value.text.trim().isNotEmpty && values[e.key] == null) {
            throw const FormatException(
              'Темп: укажите мин:сек/км, например 6:30',
            );
          }
          continue;
        }
        if (e.key == 'name' || e.key == 'timezone') {
          if (e.value.text.trim().isNotEmpty) {
            values[e.key] = e.value.text.trim();
          }
        } else {
          final text = e.value.text.trim().replaceAll(',', '.');
          if (text.isNotEmpty && num.tryParse(text) == null) {
            throw FormatException('Проверьте поле: ${e.key}');
          }
          values[e.key] = text.isEmpty
              ? null
              : ['age', 'max_hr', 'rest_hr'].contains(e.key)
              ? num.parse(text).toInt()
              : num.parse(text);
        }
      }
      if (widget.onboarding) values['onboarding_completed'] = true;
      await context.read<AuthState>().update(values);
      if (mounted && !widget.onboarding) Navigator.pop(context);
    }, success: 'Профиль сохранён');
    if (mounted) setState(() => saving = false);
  }

  Widget choice(
    String title,
    List<(String, String)> options,
    String? selected,
    ValueChanged<String> change,
  ) => PwaCard(
    title: title,
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          ChoiceChip(
            label: Text(o.$2),
            selected: selected == o.$1,
            onSelected: (_) => setState(() => change(o.$1)),
          ),
      ],
    ),
  );
  Widget input(String key, String title, {String? hint}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: fields[key],
      keyboardType: ['name', 'timezone'].contains(key)
          ? TextInputType.text
          : key == 'easy_pace_min_km'
          ? TextInputType.datetime
          : const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: title, helperText: hint),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final parts = [
      choice(
        'Ваш пол',
        [('male', 'Мужской'), ('female', 'Женский')],
        gender,
        (v) => gender = v,
      ),
      choice(
        'Ваш уровень',
        [
          ('beginner', 'Начинающий'),
          ('intermediate', 'Средний'),
          ('advanced', 'Продвинутый'),
        ],
        level,
        (v) => level = v,
      ),
      choice(
        'Ваша цель',
        [
          ('5k', '5 км'),
          ('10k', '10 км'),
          ('half_marathon', 'Полумарафон'),
          ('marathon', 'Марафон'),
          ('fitness', 'Для здоровья'),
        ],
        goal,
        (v) => goal = v,
      ),
      PwaCard(
        title: 'Объём и расписание',
        child: Column(
          children: [
            input('weekly_km', 'Текущий объём, км в неделю'),
            Wrap(
              spacing: 5,
              children: [
                for (var d = 1; d <= 7; d++)
                  ChoiceChip(
                    label: Text('$d'),
                    selected: days == d,
                    onSelected: (_) => setState(() => days = d),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Дней для тренировок в неделю',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 16),
            input(
              'easy_pace_min_km',
              'Лёгкий темп, мин:сек/км',
              hint: 'Например, 6:30/км. Можно оставить пустым.',
            ),
            input('max_hr', 'Максимальный пульс'),
            input('rest_hr', 'Пульс покоя'),
            input(
              'timezone',
              'Часовой пояс',
              hint: 'Например, Asia/Yekaterinburg или Europe/Moscow',
            ),
          ],
        ),
      ),
    ];
    return StandalonePage(
      title: widget.onboarding
          ? 'Расскажите о себе'
          : tr(context, 'header.profile'),
      body: PageBody(
        children: [
          if (widget.onboarding) ...[
            LinearProgressIndicator(value: (step + 1) / 4),
            const SizedBox(height: 24),
            Text(
              'Шаг ${step + 1} из 4',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            parts[step],
          ] else ...[
            PwaCard(
              title: 'Основные данные',
              child: Column(
                children: [
                  input('name', 'Имя'),
                  input('age', 'Возраст'),
                  input('weight', 'Вес, кг'),
                  input('height', 'Рост, см'),
                ],
              ),
            ),
            ...parts,
            if (context.read<AuthState>().googleSupported)
              PwaCard(
                title: 'Google-аккаунт',
                child:
                    context.watch<AuthState>().user?.profile['google_linked'] ==
                        true
                    ? const Row(
                        children: [
                          Icon(Icons.check_circle_outline, size: 18),
                          SizedBox(width: 8),
                          Text('Google подключён'),
                        ],
                      )
                    : OutlinedButton(
                        onPressed: saving
                            ? null
                            : () async {
                                setState(() => saving = true);
                                final auth = context.read<AuthState>();
                                final linked = await auth.linkGoogle();
                                if (mounted) {
                                  setState(() => saving = false);
                                  if (context.mounted &&
                                      (linked || auth.error != null)) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          linked
                                              ? 'Google подключён'
                                              : auth.error!,
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                        child: const Text('Привязать Google'),
                      ),
              ),
            TextButton.icon(
              onPressed: () => openPage(context, const PasswordScreen()),
              icon: const Icon(Icons.lock_outline, size: 17),
              label: const Text('Изменить пароль'),
            ),
          ],
          Row(
            children: [
              if (widget.onboarding && step > 0)
                TextButton(
                  onPressed: saving ? null : () => setState(() => step--),
                  child: const Text('Назад'),
                ),
              const Spacer(),
              FilledButton(
                onPressed: saving
                    ? null
                    : widget.onboarding && step < 3
                    ? () {
                        final valid = step == 0
                            ? gender != null
                            : step == 1
                            ? level != null
                            : goal != null;
                        if (valid) setState(() => step++);
                      }
                    : save,
                child: Text(
                  saving
                      ? 'Сохраняем…'
                      : widget.onboarding && step < 3
                      ? 'Далее'
                      : 'Сохранить',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
