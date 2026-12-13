import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/tool_ui.dart';

/// Калькулятор темпа бега — прямой перенос
/// frontend-v2/public/tools/kalkulyator-tempa/index.html (та же формула
/// Ригеля, те же 5 зон, тот же дизайн — только уже нативный экран).
class PaceCalculatorScreen extends StatefulWidget {
  final VoidCallback onToggleTheme;
  const PaceCalculatorScreen({super.key, required this.onToggleTheme});

  @override
  State<PaceCalculatorScreen> createState() => _PaceCalculatorScreenState();
}

enum _ZoneColor { grey, green, blue, yellow, brand }

class _ZoneData {
  final _ZoneColor color;
  final String name;
  final double? lo;
  final double hi;
  const _ZoneData({
    required this.color,
    required this.name,
    this.lo,
    required this.hi,
  });
}

class _CalcResult {
  final double paceKm;
  final double paceMile;
  final List<_ZoneData> zones;
  _CalcResult({
    required this.paceKm,
    required this.paceMile,
    required this.zones,
  });
}

String _fmtPace(double secPerKm) {
  int m = secPerKm ~/ 60;
  int s = (secPerKm % 60).round();
  if (s == 60) {
    m++;
    s = 0;
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

Color _resolveZoneColor(_ZoneColor k, AppColors c) {
  switch (k) {
    case _ZoneColor.grey:
      return const Color(0xFF94A3B8);
    case _ZoneColor.green:
      return c.green;
    case _ZoneColor.blue:
      return c.blue;
    case _ZoneColor.yellow:
      return c.yellow;
    case _ZoneColor.brand:
      return c.brand;
  }
}

class _PaceCalculatorScreenState extends State<PaceCalculatorScreen> {
  String _distance = '21.0975';
  final _customDistanceCtrl = TextEditingController();
  final _hCtrl = TextEditingController();
  final _mCtrl = TextEditingController();
  final _sCtrl = TextEditingController();

  String? _error;
  _CalcResult? _result;

  @override
  void dispose() {
    _customDistanceCtrl.dispose();
    _hCtrl.dispose();
    _mCtrl.dispose();
    _sCtrl.dispose();
    super.dispose();
  }

  void _calcPace() {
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
        _result = null;
      });
      return;
    }
    if (totalMin <= 0) {
      setState(() {
        _error = 'Укажите целевое время.';
        _result = null;
      });
      return;
    }

    final paceSecPerKm = (totalMin * 60) / distKm;
    final paceSecPerMile = paceSecPerKm * 1.60934;

    // Эквивалентный темп на 5км по формуле Ригеля: T2 = T1 * (D2/D1)^1.06
    final t5kMin = totalMin * pow(5 / distKm, 1.06);
    final p5 = (t5kMin * 60) / 5;

    final zones = [
      _ZoneData(
        color: _ZoneColor.grey,
        name: 'Зона 1 — Восстановительный',
        lo: p5 + 90,
        hi: p5 + 150,
      ),
      _ZoneData(
        color: _ZoneColor.green,
        name: 'Зона 2 — Аэробный',
        lo: p5 + 30,
        hi: p5 + 90,
      ),
      _ZoneData(
        color: _ZoneColor.blue,
        name: 'Зона 3 — Темповый',
        lo: p5 - 15,
        hi: p5 + 30,
      ),
      _ZoneData(
        color: _ZoneColor.yellow,
        name: 'Зона 4 — Пороговый',
        lo: p5 - 45,
        hi: p5 - 15,
      ),
      _ZoneData(
        color: _ZoneColor.brand,
        name: 'Зона 5 — Интервальный',
        lo: null,
        hi: p5 - 45,
      ),
    ];

    setState(() {
      _error = null;
      _result = _CalcResult(
        paceKm: paceSecPerKm,
        paceMile: paceSecPerMile,
        zones: zones,
      );
    });
  }

  static const _faqData = [
    (
      'Как посчитать темп бега вручную?',
      'Разделите время на дистанцию: темп на км = общее время ÷ дистанция в км. Например, 5 км за 30 минут — это 6:00 на километр. Калькулятор делает это мгновенно и сразу переводит в темп на милю.',
    ),
    (
      'Чем темп на километр отличается от темпа на милю?',
      'Это одна и та же скорость, просто в разных единицах — 1 миля ≈ 1.609 км. Темп на милю всегда больше темпа на километр в минутах, потому что миля длиннее. В России и Европе принято мерить в темпе на км, в США и Британии — на милю.',
    ),
    (
      'Откуда берутся 5 тренировочных зон под мою цель?',
      'Целевой темп переводится в эквивалентный результат на 5 км (по формуле Ригеля), а от него уже рассчитываются восстановительный, аэробный, темповый, пороговый и интервальный темпы — та же логика, что и в пульсовых зонах, только через темп, а не пульс.',
    ),
    (
      'Насколько точен этот темп в реальной тренировке?',
      'Это отправная точка, а не гарантия — реальный комфортный темп зависит от рельефа, погоды, усталости и текущей формы. AI-тренер уточняет зоны по мере роста результатов, опираясь на историю ваших реальных пробежек, а не только на формулу.',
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
            toolTag(c, Icons.speed, 'КАЛЬКУЛЯТОР'),
            const SizedBox(height: 16),
            Text(
              'Калькулятор темпа бега',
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
              'Введите дистанцию и целевое время финиша — калькулятор покажет нужный темп на километр и милю, а также 5 тренировочных зон, рассчитанных под эту цель.',
            ),
            const SizedBox(height: 24),
            _calcCard(c),
            if (_result != null) ...[
              const SizedBox(height: 24),
              _zonesSection(c, _result!.zones),
            ],
            const SizedBox(height: 32),
            ...toolFaqItems(context, c, _faqData),
            const SizedBox(height: 16),
            toolCtaBlock(
              c,
              title: 'Получите план тренировок под этот темп',
              body: 'AI-тренер построит план с учётом вашей цели и текущей формы — не просто калькулятор, а адаптивная программа.',
              buttonText: 'Построить план бесплатно →',
              utmCampaign: 'kalkulyator-tempa',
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
        toolFieldLabel(c, 'ДИСТАНЦИЯ'),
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
        toolFieldLabel(c, 'ЦЕЛЕВОЕ ВРЕМЯ ФИНИША'),
        toolTimeInputRow(c, hCtrl: _hCtrl, mCtrl: _mCtrl, sCtrl: _sCtrl),
        const SizedBox(height: 20),
        toolCalcButton(c, 'Рассчитать темп', _calcPace),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: c.red, fontSize: 13)),
        ],
        if (_result != null) ...[
          const SizedBox(height: 20),
          _resultHero(c, _result!),
        ],
      ],
    ),
  );

  Widget _resultHero(AppColors c, _CalcResult r) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 24),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [c.brand, const Color(0xFFFF6B35)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(AppRadius.rLg),
    ),
    child: Column(
      children: [
        Text(
          'ЦЕЛЕВОЙ ТЕМП',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
            color: Colors.white.withValues(alpha: 0.85),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${_fmtPace(r.paceKm)} /км',
          style: const TextStyle(
            fontSize: 40,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${_fmtPace(r.paceMile)} /милю',
          style: TextStyle(
            fontSize: 14,
            color: Colors.white.withValues(alpha: 0.85),
          ),
        ),
      ],
    ),
  );

  Widget _zonesSection(AppColors c, List<_ZoneData> zones) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Тренировочные зоны под вашу цель',
        style: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontFamilyFallback: const ['NotoSans'],
          fontSize: 19,
          fontWeight: FontWeight.w800,
          color: c.text,
          letterSpacing: -0.3,
        ),
      ),
      const SizedBox(height: 12),
      ...zones.map((z) => _zoneRow(c, z)),
    ],
  );

  Widget _zoneRow(AppColors c, _ZoneData z) {
    final color = _resolveZoneColor(z.color, c);
    final paceText = z.lo == null
        ? '< ${_fmtPace(z.hi)}'
        : '${_fmtPace(z.hi)}–${_fmtPace(z.lo!)}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(AppRadius.rMd),
      ),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              z.name,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: c.text,
              ),
            ),
          ),
          Text(
            paceText,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: c.text,
            ),
          ),
        ],
      ),
    );
  }
}
