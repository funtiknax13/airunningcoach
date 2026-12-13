import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../state/app_settings.dart';
import '../state/coach_store.dart';
import '../theme/app_theme.dart';

String tr(BuildContext context, String key) =>
    context.watch<AppSettings>().t(key);
String pace(dynamic value) {
  if (value == null || number(value) <= 0) return '—';
  final seconds = (number(value) * 60).round();
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

String duration(dynamic value) {
  final seconds = (number(value) * 60).round();
  return seconds >= 3600
      ? '${seconds ~/ 3600}ч ${(seconds % 3600) ~/ 60}м'
      : '${seconds ~/ 60}м ${seconds % 60}с';
}

/// Same input formats as frontend-v2/src/utils/time.ts. API values remain minutes.
double? parseDuration(String input) {
  final parts = input.trim().replaceAll(',', '.').split(':');
  if (parts.isEmpty ||
      parts.length > 3 ||
      parts.any((p) => !RegExp(r'^\d+(\.\d+)?$').hasMatch(p.trim()))) {
    return null;
  }
  final values = parts.map((p) => double.parse(p.trim())).toList();
  if (values.length > 1 && values.last >= 60 ||
      values.length == 3 && values[1] >= 60) {
    return null;
  }
  final value = values.length == 1
      ? values[0]
      : values.length == 2
      ? values[0] + values[1] / 60
      : values[0] * 60 + values[1] + values[2] / 60;
  return value > 0 && value.isFinite ? value : null;
}

double? parsePace(String input) {
  if (!RegExp(r'^\d{1,2}:[0-5]\d$').hasMatch(input.trim())) return null;
  final value = parseDuration(input);
  return value != null && value >= 3 && value <= 14 ? value : null;
}

String durationInput(dynamic value) {
  if (value == null) return '';
  final total = (number(value) * 60).round();
  final minutes = (total % 3600) ~/ 60, seconds = total % 60;
  final tail =
      '${minutes.toString().padLeft(total >= 3600 ? 2 : 1, '0')}:${seconds.toString().padLeft(2, '0')}';
  return total >= 3600 ? '${total ~/ 3600}:$tail' : tail;
}

String fmtDate(
  BuildContext context,
  dynamic value, [
  String pattern = 'd MMM yyyy',
]) {
  final date = dateOf(value);
  return date == null
      ? '—'
      : DateFormat(pattern, context.read<AppSettings>().language).format(date);
}

String workoutName(BuildContext context, dynamic type) =>
    tr(context, 'plan.type.${type?.toString() ?? 'easy'}');
Color workoutColor(BuildContext context, dynamic type) => switch (type) {
  'tempo' => colorsOf(context).yellow,
  'interval' => colorsOf(context).red,
  'long' => colorsOf(context).blue,
  'rest' => colorsOf(context).text3,
  _ => colorsOf(context).green,
};
Future<void> perform(
  BuildContext context,
  Future<void> Function() task, {
  String? success,
}) async {
  try {
    await task();
    if (context.mounted && success != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(success)));
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: colorsOf(context).red,
        ),
      );
    }
  }
}

Future<bool> confirmAction(BuildContext context, String text) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr(context, 'btn.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Подтвердить'),
          ),
        ],
      ),
    ) ??
    false;
void openPage(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

class PwaCard extends StatelessWidget {
  const PwaCard({
    super.key,
    required this.child,
    this.title,
    this.icon,
    this.trailing,
    this.padding = 16,
  });
  final Widget child;
  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final double padding;
  @override
  Widget build(BuildContext context) {
    final c = colorsOf(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null) ...[
              Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: c.brand, size: 18),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      title!,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 16),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.refresh});
  final List<Widget> children;
  final Future<void> Function()? refresh;
  @override
  Widget build(BuildContext context) {
    final list = ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      physics: const AlwaysScrollableScrollPhysics(),
      children: children,
    );
    return refresh == null
        ? list
        : RefreshIndicator(onRefresh: refresh!, child: list);
  }
}

class EmptyMessage extends StatelessWidget {
  const EmptyMessage(this.text, {super.key, this.icon = Icons.directions_run});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      children: [
        Icon(icon, size: 32, color: colorsOf(context).text3),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: colorsOf(context).text2),
        ),
      ],
    ),
  );
}

class LoadNotice extends StatelessWidget {
  const LoadNotice(this.section, {super.key, this.retry});
  final String section;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) {
    final store = context.watch<CoachStore>();
    if (store.loading.contains(section)) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }
    final error = store.errors[section];
    if (error == null) return const SizedBox.shrink();
    return PwaCard(
      child: Column(
        children: [
          Text(error, style: TextStyle(color: colorsOf(context).red)),
          if (retry != null)
            TextButton(onPressed: retry, child: const Text('Повторить')),
        ],
      ),
    );
  }
}

class MetricGrid extends StatelessWidget {
  const MetricGrid(this.metrics, {super.key});
  final List<(String, String, String)> metrics;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final m in metrics)
          SizedBox(
            width: (box.maxWidth - 10) / 2,
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: colorsOf(context).surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colorsOf(context).border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.$1,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorsOf(context).text2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: m.$2,
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text: ' ${m.$3}',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorsOf(context).text3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class ActivityRow extends StatelessWidget {
  const ActivityRow(this.activity, {super.key, this.onTap, this.trailing});
  final Json activity;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final c = colorsOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: c.brandLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    activity['activity_type'] == 'ride'
                        ? Icons.pedal_bike
                        : Icons.directions_run,
                    color: c.brand,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fmtDate(context, activity['date']),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        activity['notes']?.toString().isNotEmpty == true
                            ? activity['notes'].toString()
                            : 'Пробежка',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.text3, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 20,
              runSpacing: 6,
              children: [
                Text(
                  '${number(activity['distance_km']).toStringAsFixed(2)} км',
                  style: TextStyle(color: c.brand, fontWeight: FontWeight.w800),
                ),
                Text('${pace(activity['pace_min_per_km'])} /км'),
                Text(duration(activity['duration_min'])),
                if (activity['avg_heart_rate'] != null)
                  Text(
                    '♥ ${activity['avg_heart_rate']}',
                    style: TextStyle(color: c.red),
                  ),
                if (activity['elevation_gain'] != null)
                  Text(
                    '↑ ${number(activity['elevation_gain']).round()} м',
                    style: TextStyle(color: c.green),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class WorkoutContent extends StatelessWidget {
  const WorkoutContent(this.workout, {super.key, this.compact = false});
  final Json workout;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final c = colorsOf(context);
    final structure = object(workout['plan_structure']);
    final resolved = object(structure['resolved']);
    final segments = objects(resolved['segments']).isNotEmpty
        ? objects(resolved['segments'])
        : objects(structure['segments']);
    final single = segments.length == 1 ? segments.first : <String, dynamic>{};
    final distance = resolved['distance_km'] ?? workout['distance_km'];
    final time = resolved['duration_min'] ?? workout['duration_min'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          workoutName(context, workout['workout_type']),
          style: TextStyle(
            color: workoutColor(context, workout['workout_type']),
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
        if (workout['description']?.toString().isNotEmpty == true)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              workout['description'].toString(),
              style: TextStyle(fontSize: 13, color: c.text2),
            ),
          ),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            if (distance != null)
              _chip(context, '${number(distance).toStringAsFixed(1)} км'),
            if (time != null) _chip(context, duration(time)),
            if (single['pace'] is List)
              _chip(context, '${_paceRange(single['pace'])}/км')
            else if (workout['target_pace_min_km'] != null)
              _chip(context, '≈ ${pace(workout['target_pace_min_km'])}/км')
            else if (workout['workout_type'] != 'rest')
              _chip(context, 'По ощущениям'),
            if (single['hr'] is List)
              _chip(
                context,
                '♥ ${_hrRange(single['hr'], resolved['hr_confidence'] == 'low')}',
              ),
          ],
        ),
        if (segments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Row(
                children: [
                  for (final s in segments)
                    Expanded(
                      flex:
                          (number(s['duration_min'] ?? s['distance_km'] ?? 1) *
                                  10)
                              .round()
                              .clamp(1, 100000),
                      child: Container(
                        height: compact ? 5 : 8,
                        color: workoutColor(context, s['zone'] ?? 'easy'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (!compact && segments.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            dense: true,
            title: const Text(
              'Отрезки тренировки',
              style: TextStyle(fontSize: 12),
            ),
            children: [
              for (final s in segments)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _segmentName(s['kind']),
                          style: TextStyle(fontSize: 12, color: c.text2),
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _segmentValue(s),
                            style: const TextStyle(fontSize: 12),
                          ),
                          if (s['pace'] is List)
                            Text(
                              '${_paceRange(s['pace'])}/км',
                              style: TextStyle(fontSize: 10, color: c.text2),
                            ),
                          if (s['hr'] is List)
                            Text(
                              '♥ ${_hrRange(s['hr'], resolved['hr_confidence'] == 'low')}',
                              style: TextStyle(fontSize: 10, color: c.text3),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        if (!compact && structure['comment'] != null)
          Text(
            structure['comment'].toString(),
            style: TextStyle(color: c.text2, fontSize: 12),
          ),
      ],
    );
  }

  Widget _chip(BuildContext context, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: colorsOf(context).surface2,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: colorsOf(context).border),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, color: colorsOf(context).text2),
    ),
  );
  String _paceRange(dynamic value) {
    final range = value as List;
    return range.length < 2 ? '—' : '${pace(range[0])}–${pace(range[1])}';
  }

  String _hrRange(dynamic value, bool approximate) {
    final range = value as List;
    return range.length < 2
        ? '—'
        : '${approximate ? '≈' : ''}${range[0]}–${range[1]}';
  }

  String _segmentName(dynamic value) =>
      const {
        'warmup': 'Разминка',
        'cooldown': 'Заминка',
        'run': 'Бег',
        'steady': 'Темповой блок',
        'intervals': 'Интервалы',
        'run_walk': 'Бег / ходьба',
        'walk': 'Ходьба',
      }[value] ??
      '$value';
  String _segmentValue(Json s) {
    if (s['kind'] == 'intervals') {
      return '${s['reps']} × ${s['distance_m']?.toString() ?? s['duration_s'].toString()}${s['distance_m'] != null ? ' м' : ' с'}';
    }
    if (s['kind'] == 'run_walk') {
      return '${s['reps']} × ${s['run_s']}/${s['walk_s']} с';
    }
    return s['distance_km'] != null
        ? '${number(s['distance_km']).toStringAsFixed(2)} км'
        : s['duration_min'] != null
        ? duration(s['duration_min'])
        : '';
  }
}

class StandalonePage extends StatelessWidget {
  const StandalonePage({
    super.key,
    required this.title,
    required this.body,
    this.actions,
  });
  final String title;
  final Widget body;
  final List<Widget>? actions;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      actions: actions,
    ),
    body: SafeArea(top: false, child: body),
  );
}
