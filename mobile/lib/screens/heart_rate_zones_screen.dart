import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/tool_ui.dart';

/// Калькулятор пульсовых зон — перенос
/// frontend-v2/public/tools/pulsovye-zony/index.html (метод Карвонена).
class HeartRateZonesScreen extends StatefulWidget {
  final VoidCallback onToggleTheme;
  const HeartRateZonesScreen({super.key, required this.onToggleTheme});

  @override
  State<HeartRateZonesScreen> createState() => _HeartRateZonesScreenState();
}

class _ZoneDef {
  final Color color;
  final String name;
  final String desc;
  final double lo, hi; // доля от резерва/максимума пульса
  const _ZoneDef({
    required this.color,
    required this.name,
    required this.desc,
    required this.lo,
    required this.hi,
  });
}

const _greyZone = Color(0xFF94A3B8);

List<_ZoneDef> _zoneDefs(AppColors c) => [
  _ZoneDef(
    color: _greyZone,
    name: 'Зона 1 — Восстановление',
    desc: 'Очень лёгкая нагрузка, разминка и заминка.',
    lo: 0.50,
    hi: 0.60,
  ),
  _ZoneDef(
    color: c.green,
    name: 'Зона 2 — Аэробная',
    desc: 'Разговорный темп. Строит выносливость.',
    lo: 0.60,
    hi: 0.70,
  ),
  _ZoneDef(
    color: c.blue,
    name: 'Зона 3 — Темповая',
    desc: 'Комфортно-тяжело. Марафонский темп.',
    lo: 0.70,
    hi: 0.80,
  ),
  _ZoneDef(
    color: c.yellow,
    name: 'Зона 4 — Пороговая',
    desc: 'Тяжело, но контролируемо.',
    lo: 0.80,
    hi: 0.90,
  ),
  _ZoneDef(
    color: c.brand,
    name: 'Зона 5 — Максимальная',
    desc: 'Короткие интервалы на пределе.',
    lo: 0.90,
    hi: 1.00,
  ),
];

class _ZoneResult {
  final int maxHr;
  final int? restHr;
  final List<(int, int)> ranges; // (lo, hi) уд/мин на зону
  const _ZoneResult({
    required this.maxHr,
    required this.restHr,
    required this.ranges,
  });
}

class _HeartRateZonesScreenState extends State<HeartRateZonesScreen> {
  final _ageCtrl = TextEditingController();
  final _maxHrCtrl = TextEditingController();
  final _restHrCtrl = TextEditingController();
  String? _error;
  _ZoneResult? _result;

  @override
  void dispose() {
    _ageCtrl.dispose();
    _maxHrCtrl.dispose();
    _restHrCtrl.dispose();
    super.dispose();
  }

  void _calc() {
    FocusScope.of(context).unfocus();
    final age = int.tryParse(_ageCtrl.text) ?? 0;
    final maxHrInput = int.tryParse(_maxHrCtrl.text) ?? 0;
    final restHr = int.tryParse(_restHrCtrl.text) ?? 0;

    final maxHr = maxHrInput > 0 ? maxHrInput : (age > 0 ? 220 - age : 0);
    if (maxHr <= 0) {
      setState(() {
        _error = 'Укажите возраст или известный максимальный пульс.';
        _result = null;
      });
      return;
    }

    final useKarvonen = restHr > 0;
    final c = colorsOf(context);
    final ranges = _zoneDefs(c).map((z) {
      if (useKarvonen) {
        return (
          (((maxHr - restHr) * z.lo) + restHr).round(),
          (((maxHr - restHr) * z.hi) + restHr).round(),
        );
      }
      return ((maxHr * z.lo).round(), (maxHr * z.hi).round());
    }).toList();

    setState(() {
      _error = null;
      _result = _ZoneResult(
        maxHr: maxHr,
        restHr: useKarvonen ? restHr : null,
        ranges: ranges,
      );
    });
  }

  static const _faqData = [
    (
      'Что такое пульсовые зоны и зачем они нужны?',
      'Это диапазоны пульса, каждый из которых даёт свой тренировочный эффект — от восстановления до максимальной нагрузки. Тренируясь в нужной зоне, вы точно знаете, лёгкая это пробежка или интервалы, а не ориентируетесь на ощущения.',
    ),
    (
      'Чем метод Карвонена отличается от расчёта «% от максимума»?',
      'Метод Карвонена учитывает пульс покоя — показатель общей тренированности сердца, поэтому зоны получаются точнее, особенно у опытных бегунов с низким пульсом покоя. Без пульса покоя зоны считаются просто как процент от максимального пульса.',
    ),
    (
      'Как точно измерить пульс покоя?',
      'Утром, сразу после пробуждения, не вставая с кровати — посчитайте удары за 60 секунд. Сделайте так несколько дней подряд и возьмите среднее значение, разовое измерение может быть неточным.',
    ),
    (
      'В какой зоне нужно бегать большинство тренировок?',
      'По правилу 80/20 около 80% объёма должно приходиться на зоны 1-2 (лёгкий, разговорный темп), и только 20% — на зоны 3-5. Большинство любителей бегают слишком быстро на лёгких тренировках и не выдерживают этот баланс.',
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
            toolTag(c, Icons.favorite_border, 'КАЛЬКУЛЯТОР'),
            const SizedBox(height: 16),
            Text(
              'Калькулятор пульсовых зон',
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
              'Укажите возраст (или свой известный максимальный пульс) — калькулятор рассчитает 5 тренировочных зон по методу Карвонена. Если укажете пульс покоя, расчёт будет точнее.',
            ),
            const SizedBox(height: 24),
            _calcCard(c),
            const SizedBox(height: 32),
            ...toolFaqItems(context, c, _faqData),
            const SizedBox(height: 16),
            toolCtaBlock(
              c,
              title: 'AI-тренер точнее калькулятора',
              body: 'Загрузите пробежки — AI определит ваши реальные пульсовые зоны по фактическим данным, а не по формуле.',
              buttonText: 'Проверить свои зоны →',
              utmCampaign: 'pulsovye-zony',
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
        toolFieldLabel(c, 'ВОЗРАСТ'),
        TextField(
          controller: _ageCtrl,
          keyboardType: TextInputType.number,
          decoration: toolFieldDecoration(c).copyWith(hintText: 'напр. 30'),
          style: TextStyle(color: c.text, fontSize: 15),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Макс. пульс оценивается как 220 − возраст',
            style: TextStyle(fontSize: 11, color: c.text3),
          ),
        ),
        const SizedBox(height: 20),
        toolFieldLabel(c, 'ИЗВЕСТНЫЙ МАКС. ПУЛЬС (ЕСЛИ ЕСТЬ)'),
        TextField(
          controller: _maxHrCtrl,
          keyboardType: TextInputType.number,
          decoration: toolFieldDecoration(c).copyWith(hintText: 'напр. 188'),
          style: TextStyle(color: c.text, fontSize: 15),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Необязательно — перебивает расчёт по возрасту',
            style: TextStyle(fontSize: 11, color: c.text3),
          ),
        ),
        const SizedBox(height: 20),
        toolFieldLabel(c, 'ПУЛЬС ПОКОЯ (ЕСЛИ ИЗВЕСТЕН)'),
        TextField(
          controller: _restHrCtrl,
          keyboardType: TextInputType.number,
          decoration: toolFieldDecoration(c).copyWith(hintText: 'напр. 58'),
          style: TextStyle(color: c.text, fontSize: 15),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Необязательно — без него зоны считаются от % от макс. пульса',
            style: TextStyle(fontSize: 11, color: c.text3),
          ),
        ),
        const SizedBox(height: 20),
        toolCalcButton(c, 'Рассчитать зоны', _calc),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: c.red, fontSize: 13)),
        ],
        if (_result != null) ...[
          const SizedBox(height: 16),
          Text.rich(
            TextSpan(
              style: TextStyle(fontSize: 13, color: c.text2),
              children: [
                const TextSpan(text: 'Максимальный пульс: '),
                TextSpan(
                  text: '${_result!.maxHr} уд/мин',
                  style: TextStyle(fontWeight: FontWeight.w700, color: c.text),
                ),
                TextSpan(
                  text: _result!.restHr != null
                      ? ' · метод Карвонена (с учётом пульса покоя ${_result!.restHr})'
                      : ' · расчёт по % от максимума (укажите пульс покоя для точности)',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ..._zoneRows(c),
        ],
      ],
    ),
  );

  List<Widget> _zoneRows(AppColors c) {
    final defs = _zoneDefs(c);
    final ranges = _result!.ranges;
    return [
      for (var i = 0; i < defs.length; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: c.surface2,
            border: Border.all(color: c.border),
            borderRadius: BorderRadius.circular(AppRadius.rMd),
          ),
          child: Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: defs[i].color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  defs[i].name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: c.text,
                  ),
                ),
              ),
              Text(
                '${ranges[i].$1}–${ranges[i].$2} уд/мин',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: c.text,
                ),
              ),
            ],
          ),
        ),
    ];
  }
}
