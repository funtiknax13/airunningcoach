import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/coach_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';
import '../../widgets/volume_chart.dart';
import 'activities_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.navigate});
  final ValueChanged<int> navigate;
  @override
  Widget build(BuildContext context) {
    final store = context.watch<CoachStore>();
    final stats = store.stats, c = colorsOf(context);
    final today = store.workouts
        .where(
          (w) =>
              w['planned_date']?.toString().startsWith(
                dayKey(DateTime.now()),
              ) ==
              true,
        )
        .firstOrNull;
    final goals = store.goals.where((g) => g['is_active'] == true).toList();
    final longest = store.activities
        .where((a) => a['activity_type'] == 'run')
        .fold<double>(0, (v, a) => math.max(v, number(a['distance_km'])));
    final insights = store.insights['ai_insights'] is List
        ? store.insights['ai_insights'] as List
        : [];
    // PWA mobile CSS puts the right column (today + insights) before statistics.
    return PageBody(
      refresh: store.loadDashboard,
      children: [
        PwaCard(
          title: tr(context, 'dash.today'),
          icon: Icons.today,
          trailing: TextButton(
            onPressed: () => navigate(2),
            child: Text(tr(context, 'dash.fullPlan')),
          ),
          child: today == null
              ? Column(
                  children: [
                    EmptyMessage(
                      tr(context, 'dash.noPlan'),
                      icon: Icons.calendar_month_outlined,
                    ),
                    FilledButton(
                      onPressed: () => navigate(2),
                      child: Text(tr(context, 'plan.generate')),
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: c.brandLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          Text(
                            fmtDate(context, today['planned_date'], 'd'),
                            style: TextStyle(
                              fontSize: 23,
                              color: c.brand,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            fmtDate(context, today['planned_date'], 'MMM'),
                            style: TextStyle(fontSize: 9, color: c.text3),
                          ),
                          Text(
                            fmtDate(context, today['planned_date'], 'E'),
                            style: TextStyle(fontSize: 9, color: c.text3),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: WorkoutContent(today, compact: true)),
                    if ([
                      'completed',
                      'approximate',
                    ].contains(today['completion_status']))
                      Icon(Icons.check_circle, color: c.green, size: 18),
                  ],
                ),
        ),
        LoadNotice('insights'),
        PwaCard(
          title: tr(context, 'ai.title'),
          icon: Icons.psychology_outlined,
          trailing: TextButton(
            onPressed: () => navigate(5),
            child: Text(tr(context, 'dash.toCoach')),
          ),
          child: insights.isEmpty
              ? EmptyMessage(
                  tr(context, 'ai.empty'),
                  icon: Icons.smart_toy_outlined,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final item in insights.take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.lightbulb_outline,
                              size: 15,
                              color: c.brand,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                item.toString(),
                                style: TextStyle(fontSize: 13, color: c.text2),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        LoadNotice('stats', retry: store.loadDashboard),
        PwaCard(
          padding: 12,
          child: Row(
            children: [
              Icon(Icons.calendar_today_outlined, size: 14, color: c.text3),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  stats['period']?.toString() ?? 'Текущий месяц',
                  style: TextStyle(color: c.text2, fontSize: 12),
                ),
              ),
              if (number(stats['distance_delta']) != 0)
                Text(
                  '${number(stats['distance_delta']) > 0 ? '↑ ' : '↓ '}${number(stats['distance_delta']).abs().toStringAsFixed(1)} км',
                  style: TextStyle(
                    fontSize: 11,
                    color: number(stats['distance_delta']) > 0
                        ? c.green
                        : c.red,
                  ),
                ),
            ],
          ),
        ),
        MetricGrid([
          (
            tr(context, 'stats.km'),
            stats.isEmpty
                ? '—'
                : number(stats['total_distance_km']).toStringAsFixed(1),
            'км',
          ),
          (
            tr(context, 'stats.pace'),
            pace(stats['average_pace_min_km']),
            '/км',
          ),
          (
            tr(context, 'stats.count'),
            stats['activities_count']?.toString() ?? '—',
            '',
          ),
          (
            tr(context, 'stats.time'),
            stats.isEmpty ? '—' : duration(stats['total_time_min']),
            '',
          ),
        ]),
        const SizedBox(height: 16),
        if (store.activities.isNotEmpty)
          PwaCard(
            title: 'Объём по неделям',
            icon: Icons.bar_chart,
            child: VolumeChart(store.activities),
          ),
        PwaCard(
          title: tr(context, 'dash.recentRuns'),
          icon: Icons.directions_run,
          trailing: TextButton(
            onPressed: () => navigate(1),
            child: Text(tr(context, 'dash.viewAll')),
          ),
          child: store.activities.isEmpty
              ? EmptyMessage(tr(context, 'activities.empty'))
              : Column(
                  children: [
                    for (final activity in store.activities.take(4))
                      ActivityRow(
                        activity,
                        onTap: () => openPage(
                          context,
                          ActivityDetailScreen(
                            id: number(activity['id']).toInt(),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        PwaCard(
          title: tr(context, 'dash.activeGoals'),
          icon: Icons.track_changes,
          trailing: TextButton(
            onPressed: () => navigate(3),
            child: Text(tr(context, 'dash.viewAll')),
          ),
          child: goals.isEmpty
              ? EmptyMessage(
                  tr(context, 'goals.empty'),
                  icon: Icons.flag_outlined,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final goal in goals)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              goal['description']?.toString().isNotEmpty == true
                                  ? goal['description'].toString()
                                  : goal['goal_type'].toString(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 4,
                              children: [
                                if (goal['target_distance_km'] != null)
                                  Text(
                                    '🏃 ${goal['target_distance_km']} км',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: c.text2,
                                    ),
                                  ),
                                if (goal['target_date'] != null)
                                  Text(
                                    '📅 ${fmtDate(context, goal['target_date'])}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: c.text2,
                                    ),
                                  ),
                              ],
                            ),
                            if (number(goal['target_distance_km']) > 0) ...[
                              const SizedBox(height: 10),
                              LinearProgressIndicator(
                                value:
                                    (longest /
                                            number(goal['target_distance_km']))
                                        .clamp(0, 1),
                                minHeight: 3,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Лучшая пробежка: ${longest.toStringAsFixed(1)} / ${goal['target_distance_km']} км',
                                style: TextStyle(fontSize: 10, color: c.text3),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
