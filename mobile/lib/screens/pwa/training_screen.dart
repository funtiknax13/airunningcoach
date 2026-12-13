import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/auth_state.dart';
import '../../state/coach_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';
import 'subscription_screen.dart';

class TrainingScreen extends StatefulWidget {
  const TrainingScreen({super.key});
  @override
  State<TrainingScreen> createState() => _TrainingScreenState();
}

class _TrainingScreenState extends State<TrainingScreen> {
  DateTime week = monday(DateTime.now());
  int weeks = 1;
  bool today = false;
  final Set<int> busy = {};
  Future<void> act(Json w, String verb, {String? rpe}) async {
    final id = number(w['id']).toInt();
    if (busy.contains(id)) return;
    setState(() => busy.add(id));
    final store = context.read<CoachStore>();
    await perform(context, () async {
      if (verb == 'feedback') {
        await store.api.post('/training/workouts/$id/feedback', {'rpe': rpe});
      } else {
        await store.api.put('/training/workouts/$id/$verb');
      }
      await store.loadWorkouts();
      await store.badges();
    });
    if (mounted) setState(() => busy.remove(id));
  }

  Future<void> generate() async {
    final store = context.read<CoachStore>();
    await perform(context, () async {
      final zones = object(await store.api.get('/training/zones'));
      if (object(zones['data_status'])['needs_data'] == true && mounted) {
        final proceed = await confirmAction(
          context,
          'Данных о темпе пока мало. Создать план с предварительными ориентирами?',
        );
        if (!proceed) return;
      }
      await store.generate(weeks, today);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<CoachStore>();
    final c = colorsOf(context);
    final rows =
        store.workouts.where((w) {
          final date = dateOf(w['planned_date']);
          return date != null &&
              !date.isBefore(week) &&
              date.isBefore(week.add(const Duration(days: 7)));
        }).toList()..sort(
          (a, b) => a['planned_date'].toString().compareTo(
            b['planned_date'].toString(),
          ),
        );
    final active = rows.where((w) => w['workout_type'] != 'rest').toList();
    final done = active
        .where(
          (w) => ['completed', 'approximate'].contains(w['completion_status']),
        )
        .length;
    final km = active.fold<double>(0, (v, w) => v + number(w['distance_km']));
    return PageBody(
      refresh: store.loadWorkouts,
      children: [
        PwaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<int>(
                segments: [
                  const ButtonSegment(value: 1, label: Text('Неделя')),
                  ButtonSegment(
                    value: 4,
                    label: const Text('Месяц'),
                    icon: context.watch<AuthState>().user?.premiumActive == true
                        ? null
                        : const Icon(Icons.workspace_premium, size: 15),
                  ),
                ],
                selected: {weeks},
                onSelectionChanged: store.generating
                    ? null
                    : (v) {
                        if (v.first == 4 &&
                            context.read<AuthState>().user?.premiumActive !=
                                true) {
                          openPage(context, const SubscriptionScreen());
                          return;
                        }
                        setState(() => weeks = v.first);
                      },
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Включить сегодняшний день',
                  style: TextStyle(fontSize: 12),
                ),
                value: today,
                onChanged: store.generating
                    ? null
                    : (v) => setState(() => today = v == true),
              ),
              FilledButton.icon(
                onPressed: store.generating ? null : generate,
                icon: const Icon(Icons.auto_awesome, size: 17),
                label: Text(
                  store.generating
                      ? 'Готовим план…'
                      : tr(context, 'plan.generate'),
                ),
              ),
              if (store.generating)
                const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
            ],
          ),
        ),
        LoadNotice('workouts', retry: store.loadWorkouts),
        PwaCard(
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => setState(
                      () => week = week.subtract(const Duration(days: 7)),
                    ),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          '${fmtDate(context, week.toIso8601String(), 'd MMM')} — ${fmtDate(context, week.add(const Duration(days: 6)).toIso8601String(), 'd MMM')}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          dayKey(week) == dayKey(monday(DateTime.now()))
                              ? 'Текущая неделя'
                              : 'Понедельник — воскресенье',
                          style: TextStyle(fontSize: 10, color: c.text3),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(
                      () => week = week.add(const Duration(days: 7)),
                    ),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              if (dayKey(week) != dayKey(monday(DateTime.now())))
                TextButton(
                  onPressed: () =>
                      setState(() => week = monday(DateTime.now())),
                  child: const Text('Сегодня'),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    '${km.toStringAsFixed(1)} км',
                    style: TextStyle(
                      color: c.brand,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    '${active.length} трен.',
                    style: TextStyle(fontSize: 12, color: c.text2),
                  ),
                  const Spacer(),
                  Text(
                    '$done/${active.length}',
                    style: TextStyle(fontSize: 12, color: c.text2),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: active.isEmpty ? 0 : done / active.length,
                minHeight: 3,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 16),
              if (rows.isEmpty)
                const EmptyMessage(
                  'На этой неделе тренировок нет',
                  icon: Icons.calendar_month_outlined,
                ),
              for (final w in rows) ...[
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.border)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 39,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color:
                              dayKey(dateOf(w['planned_date'])!) ==
                                  dayKey(DateTime.now())
                              ? c.brandLight
                              : c.surface2,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          children: [
                            Text(
                              fmtDate(
                                context,
                                w['planned_date'],
                                'E',
                              ).toUpperCase(),
                              style: TextStyle(fontSize: 9, color: c.text3),
                            ),
                            Text(
                              fmtDate(context, w['planned_date'], 'd'),
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            WorkoutContent(w),
                            if (w['plan_source'] == 'rules')
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  'План составлен алгоритмом',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: c.text3,
                                  ),
                                ),
                              ),
                            if (w['workout_type'] != 'rest') ...[
                              const SizedBox(height: 8),
                              if ([
                                'completed',
                                'approximate',
                              ].contains(w['completion_status'])) ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        w['completion_status'] == 'completed'
                                            ? '✓ Выполнено'
                                            : '≈ Частично',
                                        style: TextStyle(
                                          color: c.green,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: busy.contains(w['id'])
                                          ? null
                                          : () => act(w, 'uncomplete'),
                                      tooltip: 'Отменить отметку',
                                      icon: Icon(
                                        Icons.undo,
                                        size: 17,
                                        color: c.text3,
                                      ),
                                    ),
                                  ],
                                ),
                                if (w['rpe'] == null)
                                  Wrap(
                                    spacing: 4,
                                    children: [
                                      for (final e in const {
                                        'easy': 'Легко',
                                        'ok': 'Нормально',
                                        'hard': 'Тяжело',
                                      }.entries)
                                        OutlinedButton(
                                          onPressed: busy.contains(w['id'])
                                              ? null
                                              : () => act(
                                                  w,
                                                  'feedback',
                                                  rpe: e.key,
                                                ),
                                          child: Text(
                                            e.value,
                                            style: const TextStyle(
                                              fontSize: 10,
                                            ),
                                          ),
                                        ),
                                    ],
                                  )
                                else
                                  Text(
                                    'Самочувствие: ${const {'easy': 'Легко', 'ok': 'Нормально', 'hard': 'Тяжело'}[w['rpe']] ?? w['rpe'].toString()}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: c.text2,
                                    ),
                                  ),
                              ] else
                                OutlinedButton.icon(
                                  onPressed:
                                      busy.contains(w['id']) ||
                                          dayKey(dateOf(w['planned_date'])!)
                                                  .compareTo(
                                                    dayKey(DateTime.now()),
                                                  ) >
                                              0
                                      ? null
                                      : () => act(w, 'complete'),
                                  icon: const Icon(Icons.check, size: 15),
                                  label: Text(
                                    w['completion_status'] == 'unconfirmed'
                                        ? 'Проверить ещё раз'
                                        : 'Отметить выполнение',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
