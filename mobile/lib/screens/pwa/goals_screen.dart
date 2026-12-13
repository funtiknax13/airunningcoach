import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/coach_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';

class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.watch<CoachStore>();
    return PageBody(
      refresh: store.loadGoals,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr(context, 'nav.goals'),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: () => showGoalEditor(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Добавить цель'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LoadNotice('goals', retry: store.loadGoals),
        if (store.goals.isEmpty && !store.loading.contains('goals'))
          PwaCard(
            child: EmptyMessage(
              tr(context, 'goals.empty'),
              icon: Icons.flag_outlined,
            ),
          ),
        for (final goal in store.goals)
          PwaCard(
            title: goal['description']?.toString().isNotEmpty == true
                ? goal['description'].toString()
                : _goalType(goal['goal_type']),
            icon: Icons.track_changes,
            trailing: PopupMenuButton<String>(
              onSelected: (action) async {
                if (action == 'edit') {
                  showGoalEditor(context, goal: goal);
                  return;
                }
                if (action == 'delete' &&
                    !await confirmAction(context, 'Удалить цель?')) {
                  return;
                }
                if (!context.mounted) return;
                await perform(context, () async {
                  if (action == 'delete') {
                    await store.api.delete('/goals/${goal['id']}');
                  } else {
                    await store.api.request(
                      '/goals/${goal['id']}/$action',
                      method: 'PATCH',
                    );
                  }
                  await store.loadGoals();
                });
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: Text('Редактировать'),
                ),
                if (goal['is_active'] == true) ...[
                  const PopupMenuItem(
                    value: 'achieve',
                    child: Text('Цель достигнута'),
                  ),
                  const PopupMenuItem(
                    value: 'abandon',
                    child: Text('Отменить цель'),
                  ),
                ] else
                  const PopupMenuItem(
                    value: 'reactivate',
                    child: Text('Вернуть в активные'),
                  ),
                const PopupMenuItem(value: 'delete', child: Text('Удалить')),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  goal['is_achieved'] == true
                      ? '✓ Достигнута'
                      : goal['is_active'] == true
                      ? 'Активная'
                      : 'Отменена',
                  style: TextStyle(
                    color: goal['is_achieved'] == true
                        ? colorsOf(context).green
                        : colorsOf(context).brand,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    if (goal['target_distance_km'] != null)
                      Text('🏃 ${goal['target_distance_km']} км'),
                    if (goal['target_time_min'] != null)
                      Text('⏱ ${duration(goal['target_time_min'])}'),
                    if (goal['target_date'] != null)
                      Text('📅 ${fmtDate(context, goal['target_date'])}'),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

String _goalType(dynamic type) =>
    const {
      '5k': '5 км',
      '10k': '10 км',
      'half_marathon': 'Полумарафон',
      'full_marathon': 'Марафон',
      'custom': 'Своя цель',
    }[type] ??
    'Цель';
Future<void> showGoalEditor(BuildContext context, {Json? goal}) async {
  final store = context.read<CoachStore>();
  final description = TextEditingController(
    text: goal?['description']?.toString() ?? '',
  );
  final distance = TextEditingController(
    text: goal?['target_distance_km']?.toString() ?? '',
  );
  final time = TextEditingController(
    text: durationInput(goal?['target_time_min']),
  );
  var type = goal?['goal_type']?.toString() ?? '10k';
  DateTime? date = dateOf(goal?['target_date']);
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, change) => AlertDialog(
        title: Text(goal == null ? 'Новая цель' : 'Редактировать цель'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Дистанция'),
                items: ['5k', '10k', 'half_marathon', 'full_marathon', 'custom']
                    .map(
                      (v) =>
                          DropdownMenuItem(value: v, child: Text(_goalType(v))),
                    )
                    .toList(),
                onChanged: (v) => change(() => type = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: description,
                decoration: const InputDecoration(labelText: 'Описание'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: distance,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Целевая дистанция, км',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: time,
                keyboardType: TextInputType.datetime,
                decoration: const InputDecoration(
                  labelText: 'Целевое время, мин:сек или ч:мин:сек',
                ),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                icon: const Icon(Icons.calendar_today, size: 16),
                label: Text(
                  date == null
                      ? 'Выбрать дату'
                      : fmtDate(context, date!.toIso8601String()),
                ),
                onPressed: () async {
                  final selected = await showDatePicker(
                    context: dialog,
                    initialDate:
                        date ?? DateTime.now().add(const Duration(days: 30)),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (selected != null && dialog.mounted) {
                    change(() => date = selected);
                  }
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(dialog),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    change(() => busy = true);
                    await perform(dialog, () async {
                      if (time.text.trim().isNotEmpty &&
                          parseDuration(time.text) == null) {
                        throw const FormatException('Проверьте целевое время');
                      }
                      if (distance.text.trim().isNotEmpty &&
                          (double.tryParse(
                                    distance.text.replaceAll(',', '.'),
                                  ) ==
                                  null ||
                              number(
                                    double.tryParse(
                                      distance.text.replaceAll(',', '.'),
                                    ),
                                  ) <=
                                  0)) {
                        throw const FormatException(
                          'Укажите положительную дистанцию',
                        );
                      }
                      final payload = {
                        'goal_type': type,
                        'description': description.text.trim(),
                        'target_distance_km': double.tryParse(
                          distance.text.replaceAll(',', '.'),
                        ),
                        'target_time_min': parseDuration(time.text),
                        'target_date': date?.toIso8601String(),
                      };
                      if (goal == null) {
                        await store.api.post('/goals', payload);
                      } else {
                        await store.api.put('/goals/${goal['id']}', payload);
                      }
                      await store.loadGoals();
                      if (dialog.mounted) Navigator.pop(dialog);
                    });
                    if (dialog.mounted) change(() => busy = false);
                  },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    ),
  );
  description.dispose();
  distance.dispose();
  time.dispose();
}
