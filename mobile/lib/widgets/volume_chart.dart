import 'package:flutter/material.dart';

import '../state/coach_store.dart';
import '../theme/app_theme.dart';
import 'pwa_ui.dart';

class VolumeChart extends StatelessWidget {
  const VolumeChart(this.activities, {super.key});
  final List<Json> activities;
  @override
  Widget build(BuildContext context) {
    final start = monday(DateTime.now()).subtract(const Duration(days: 49));
    final weeks = List<double>.filled(8, 0);
    for (final activity in activities) {
      final date = dateOf(activity['date']);
      if (date == null || activity['activity_type'] != 'run') continue;
      final local = monday(date);
      final delta = DateTime.utc(
        local.year,
        local.month,
        local.day,
      ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
      if (delta >= 0 && delta < 56) {
        weeks[delta ~/ 7] += number(activity['distance_km']);
      }
    }
    final maximum = weeks.fold<double>(1, (a, b) => a > b ? a : b);
    final c = colorsOf(context);
    return SizedBox(
      height: 130,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < weeks.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      height: weeks[i] > 0
                          ? (weeks[i] / maximum * 78).clamp(4, 78)
                          : 0,
                      decoration: BoxDecoration(
                        color: i == 7 ? c.brand : const Color(0xFF2A2A3A),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      fmtDate(
                        context,
                        start.add(Duration(days: i * 7)),
                        'd.MM',
                      ),
                      style: TextStyle(fontSize: 9, color: c.text3),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      weeks[i] > 0 ? weeks[i].toStringAsFixed(0) : '',
                      style: TextStyle(
                        fontSize: 10,
                        color: i == 7 ? c.brand : c.text3,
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
}
