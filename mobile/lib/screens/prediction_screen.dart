import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/tool_ui.dart';

/// Прогноз результата на дистанции — перенос
/// frontend-v2/public/tools/prognoz-rezultata/index.html (формула Ригеля,
/// тот же дизайн, что и в калькуляторе темпа).
class PredictionScreen extends StatefulWidget {
  final VoidCallback onToggleTheme;
  const PredictionScreen({super.key, required this.onToggleTheme});

  @override
  State<PredictionScreen> createState() => _PredictionScreenState();
}

class _Target {
  final double km;
  final String label;
  const _Target(this.km, this.label);
}

const _targets = [
  _Target(5, '5 км'),
  _Target(10, '10 км'),
  _Target(21.0975, 'Полумарафон'),
  _Target(42.195, 'Марафон'),
];

class _PredCard {
  final String label;
  final bool isSame;
  final String timeText;
  final String paceText;
  const _PredCard({
    required this.label,
    required this.isSame,
    required this.timeText,
    required this.paceText,
  });
}

String _fmtTime(double totalMin) {
  final totalSec = (totalMin * 60).round();
  final h = totalSec ~/ 3600;
  final m = (totalSec % 3600) ~/ 60;
  final s = totalSec % 60;
  return h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
      : '$m:${s.toString().padLeft(2, '0')}';
}

String _fmtPace(double paceMinPerKm) {
  int m = paceMinPerKm.floor();
  int s = ((paceMinPerKm - m) * 60).round();
  if (s == 60) {
    m++;
    s = 0;
  }
  return '$m:${s.toString().padLeft(2, '0')} /км';
}

class _PredictionScreenState extends State<PredictionScreen> {
  String _distance = '5';
  final _customDistanceCtrl = TextEditingController();
  final _hCtrl = TextEditingController();
  final _mCtrl = TextEditingController();
  final _sCtrl = TextEditingController();

  String? _error;
  List<_PredCard>? _cards;

  @override
  void dispose() {
    _customDistanceCtrl.dispose();
    _hCtrl.dispose();
    _mCtrl.dispose();
    _sCtrl.dispose();
    super.dispose();
  }

  void _calc() {
    FocusScope.of(context).unfocus();
    final distKm = _distance == 'custom'
        ? double.tryParse(_customDistanceCtrl.text.replaceAll(',', '.'))
        : double.tryParse(_distance);
    final h = int.tryParse(_hCtrl.text) ?? 0;
    final m = int.tryParse(_mCtrl.text) ?? 0;
    final s = int.tryParse(_sCtrl.text) ?? 0;
    final totalMin = h * 60 + m + s / 60;

    if (distKm == null || distKm <= 0) {
      setState(() {
        _error = 'Укажите дистанцию.';
        _cards = null;
      });
      return;
    }
    if (totalMin <= 0) {
      setState(() {
        _error = 'Укажите показанное время.';
        _cards = null;
      });
      return;
    }

    final cards = _targets.map((t) {
      final isSame = (t.km - distKm).abs() < 0.05;
      final predictedMin = isSame
          ? totalMin
          : totalMin * pow(t.km / distKm, 1.06);
      final pace = predictedMin / t.km;
      return _PredCard(
        label: t.label,
        isSame: isSame,
        timeText: _fmtTime(predictedMin),
        paceText: _fmtPace(pace),
      );
    }).toList();

    setState(() {
      _error = null;
      _cards = cards;
    });
  }

  static const _faqData = [
    (
      'Насколько точна формула Ригеля?',
      'Она хорошо работает для дистанций из похожего диапазона — например, прогноз 10 км по результату на 5 км обычно точный. Для очень длинных дистанций (марафон по результату на 5 км) прогноз получается заниженным, если у вас нет отдельной подготовки к выносливости именно на такую дистанцию.',
    ),
    (
      'Работает ли прогноз в обе стороны — от короткой к длинной дистанции и наоборот?',
      'Да, формула Ригеля симметрична — можно спрогнозировать и марафон по результату на 5 км, и наоборот. Но точнее прогноз работает от короткой дистанции к длинной, а не наоборот, потому что скоростная форма переносится лучше, чем выносливость.',
    ),
    (
      'Учитывает ли калькулятор мой уровень подготовки?',
      'Нет, формула — это чистая математика по одному результату, без учёта тренировочного объёма, рельефа или погоды в день забега. AI-тренер даёт более точный прогноз, потому что видит историю всех ваших тренировок, а не одну точку данных.',
    ),
    (
      'На какую дистанцию прогноз получается точнее всего?',
      'Точнее всего — между 5 км, 10 км и полумарафоном, они близки по физиологии (в основном аэробная выносливость + скорость). Прогноз марафона по короткой дистанции стоит воспринимать как ориентир, а не финальную цель — марафон требует отдельной специальной подготовки.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = colorsOf(context);

    return Scaffold(
      backgroundColor: c.bg,
      appBar: toolAppBar(context, c, widget.onToggleTheme),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          children: [
            toolTag(c, Icons.show_chart, 'КАЛЬКУЛЯТОР'),
            const SizedBox(height: 16),
            Text(
              'Прогноз результата на дистанции',
              style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontFamilyFallback: const ['NotoSans'],
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: c.text,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.bolt, size: 14, color: c.brand),
                const SizedBox(width: 4),
                Text(
                  'Результат мгновенно, без регистрации',
                  style: TextStyle(fontSize: 13, color: c.text3),
                ),
              ],
            ),
            const SizedBox(height: 20),
            toolIntroBox(
              c,
              'Введите результат на одной дистанции (например, 5 или 10 км) — калькулятор спрогнозирует ваше вероятное время на остальных стандартных дистанциях по формуле Ригеля.',
            ),
            const SizedBox(height: 24),
            _calcCard(c),
            if (_cards != null) ...[
              const SizedBox(height: 24),
              _predGrid(c, _cards!),
            ],
            const SizedBox(height: 32),
            ...toolFaqItems(context, c, _faqData),
            const SizedBox(height: 16),
            toolCtaBlock(
              c,
              title: 'Узнайте точный прогноз с учётом вашей подготовки',
              body: 'AI-тренер учитывает не только скорость, но и объём, историю тренировок и восстановление — прогноз точнее любой формулы.',
              buttonText: 'Получить точный прогноз →',
              utmCampaign: 'prognoz-rezultata',
            ),
          ],
        ),
      ),
    );
  }

  Widget _calcCard(AppColors c) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: c.surface,
      border: Border.all(color: c.border),
      borderRadius: BorderRadius.circular(AppRadius.rLg),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        toolFieldLabel(c, 'ДИСТАНЦИЯ ЗАБЕГА'),
        DropdownButtonFormField<String>(
          initialValue: _distance,
          decoration: toolFieldDecoration(c),
          dropdownColor: c.surface,
          style: TextStyle(color: c.text, fontSize: 15),
          items: toolDistanceOptions
              .map((d) => DropdownMenuItem(value: d.$1, child: Text(d.$2)))
              .toList(),
          onChanged: (v) => setState(() => _distance = v!),
        ),
        if (_distance == 'custom') ...[
          const SizedBox(height: 16),
          toolFieldLabel(c, 'КМ'),
          TextField(
            controller: _customDistanceCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: toolFieldDecoration(c).copyWith(hintText: 'напр. 15'),
            style: TextStyle(color: c.text, fontSize: 15),
          ),
        ],
        const SizedBox(height: 20),
        toolFieldLabel(c, 'ПОКАЗАННОЕ ВРЕМЯ'),
        toolTimeInputRow(c, hCtrl: _hCtrl, mCtrl: _mCtrl, sCtrl: _sCtrl),
        const SizedBox(height: 20),
        toolCalcButton(c, 'Спрогнозировать', _calc),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: c.red, fontSize: 13)),
        ],
      ],
    ),
  );

  Widget _predGrid(AppColors c, List<_PredCard> cards) {
    // .pred-grid — repeat(auto-fit, minmax(150px,1fr)); на телефоне это 2 колонки.
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 14,
      crossAxisSpacing: 14,
      childAspectRatio: 1.15,
      children: cards.map((card) => _predCard(c, card)).toList(),
    );
  }

  Widget _predCard(AppColors c, _PredCard card) {
    final highlight = card.isSame;
    return Container(
      padding: const EdgeInsets.all(16),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: highlight ? null : c.surface2,
        gradient: highlight
            ? LinearGradient(
                colors: [c.brand, const Color(0xFFFF6B35)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        border: highlight ? null : Border.all(color: c.border),
        borderRadius: BorderRadius.circular(AppRadius.rLg),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            card.label + (card.isSame ? ' (ваш результат)' : ''),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: highlight ? Colors.white.withValues(alpha: 0.85) : c.text3,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            card.timeText,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: highlight ? Colors.white : c.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            card.paceText,
            style: TextStyle(
              fontSize: 11,
              color: highlight ? Colors.white.withValues(alpha: 0.75) : c.text3,
            ),
          ),
        ],
      ),
    );
  }
}
