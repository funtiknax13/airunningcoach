import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/tool_ui.dart';
import 'gpx_analysis_screen.dart';
import 'heart_rate_zones_screen.dart';
import 'pace_calculator_screen.dart';
import 'prediction_screen.dart';
import 'route_generator_screen.dart';
import 'running_norms_screen.dart';

/// Список инструментов без регистрации (см. frontend-v2/public/tools/) —
/// точка входа MVP v2. Пополняется по мере переноса остальных инструментов.
class ToolsHomeScreen extends StatelessWidget {
  final VoidCallback onToggleTheme;
  const ToolsHomeScreen({super.key, required this.onToggleTheme});

  @override
  Widget build(BuildContext context) {
    final c = colorsOf(context);
    final tools = [
      (
        Icons.speed,
        'Калькулятор темпа',
        'Темп по целевому времени + 5 тренировочных зон',
        (BuildContext ctx) =>
            PaceCalculatorScreen(onToggleTheme: onToggleTheme),
      ),
      (
        Icons.show_chart,
        'Прогноз результата',
        'Результат на других дистанциях по формуле Ригеля',
        (BuildContext ctx) => PredictionScreen(onToggleTheme: onToggleTheme),
      ),
      (
        Icons.file_upload_outlined,
        'Анализ GPX/FIT',
        'Дистанция, темп, пульс, сплиты — из файла трека',
        (BuildContext ctx) => GpxAnalysisScreen(onToggleTheme: onToggleTheme),
      ),
      (
        Icons.favorite_border,
        'Пульсовые зоны',
        '5 зон по методу Карвонена',
        (BuildContext ctx) =>
            HeartRateZonesScreen(onToggleTheme: onToggleTheme),
      ),
      (
        Icons.military_tech_outlined,
        'Нормативы разрядов',
        'Какой разряд по бегу даёт ваш результат (ЕВСК)',
        (BuildContext ctx) => RunningNormsScreen(onToggleTheme: onToggleTheme),
      ),
      (
        Icons.route_outlined,
        'Генератор маршрутов',
        'Кольцо или маршрут точка-точка по карте, GPX',
        (BuildContext ctx) =>
            RouteGeneratorScreen(onToggleTheme: onToggleTheme),
      ),
    ];

    return Scaffold(
      backgroundColor: c.bg,
      appBar: toolAppBar(context, c, onToggleTheme),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
          children: [
            Text(
              'Инструменты',
              style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontFamilyFallback: const ['NotoSans'],
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: c.text,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Бесплатно, без регистрации',
              style: TextStyle(fontSize: 14, color: c.text3),
            ),
            const SizedBox(height: 24),
            for (final t in tools)
              _toolCard(
                context,
                c,
                icon: t.$1,
                title: t.$2,
                subtitle: t.$3,
                builder: t.$4,
              ),
          ],
        ),
      ),
    );
  }

  Widget _toolCard(
    BuildContext context,
    AppColors c, {
    required IconData icon,
    required String title,
    required String subtitle,
    required WidgetBuilder builder,
  }) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: c.surface,
      border: Border.all(color: c.border),
      borderRadius: BorderRadius.circular(AppRadius.rLg),
    ),
    clipBehavior: Clip.antiAlias,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () =>
            Navigator.of(context).push(MaterialPageRoute(builder: builder)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: c.brandLight,
                  borderRadius: BorderRadius.circular(AppRadius.r),
                ),
                child: Icon(icon, color: c.brand, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12.5, color: c.text2),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: c.text3),
            ],
          ),
        ),
      ),
    ),
  );
}
