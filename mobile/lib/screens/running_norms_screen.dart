import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/tool_ui.dart';

/// Нормативы разрядов ЕВСК — перенос
/// frontend-v2/public/tools/normativy-bega/index.html. Калькулятор разряда
/// перенесён полностью; большую справочную таблицу "все дистанции сразу"
/// (36 строк с переключением пол/пол) сюда сознательно не переносил — она
/// дублирует то же самое, что уже показывает разбивка по выбранной дистанции,
/// и делает экран непропорционально длинным на телефоне.
class RunningNormsScreen extends StatefulWidget {
  final VoidCallback onToggleTheme;
  const RunningNormsScreen({super.key, required this.onToggleTheme});

  @override
  State<RunningNormsScreen> createState() => _RunningNormsScreenState();
}

class _DistNorm {
  final String name;
  final bool isKmMin;
  final double? km;
  final Map<String, double?> t; // msmk, ms, kms, r1, r2, r3, y1, y2, y3
  const _DistNorm({
    required this.name,
    this.isKmMin = false,
    this.km,
    required this.t,
  });

  bool get isFine => !isKmMin && km != null && km! <= 5.0;
}

const _rankOrder = ['msmk', 'ms', 'kms', 'r1', 'r2', 'r3', 'y1', 'y2', 'y3'];
const _rankLabels = {
  'msmk': 'МСМК',
  'ms': 'МС',
  'kms': 'КМС',
  'r1': 'I разряд',
  'r2': 'II разряд',
  'r3': 'III разряд',
  'y1': 'I юношеский',
  'y2': 'II юношеский',
  'y3': 'III юношеский',
};

// Нормы ЕВСК 2023-2025, раздел «Лёгкая атлетика», только бег — те же цифры,
// что в NORMS в analiz normativy-bega/index.html.
const _normsMen = <_DistNorm>[
  _DistNorm(
    name: '60 м',
    km: 0.06,
    t: {
      'msmk': 6.65,
      'ms': 6.84,
      'kms': 7.04,
      'r1': 7.34,
      'r2': 7.64,
      'r3': 8.04,
      'y1': 8.44,
      'y2': 8.94,
      'y3': 9.54,
    },
  ),
  _DistNorm(
    name: '100 м',
    km: 0.1,
    t: {
      'msmk': 10.2,
      'ms': 10.62,
      'kms': 10.94,
      'r1': 11.44,
      'r2': 12.04,
      'r3': 12.84,
      'y1': 13.74,
      'y2': 14.64,
      'y3': 15.64,
    },
  ),
  _DistNorm(
    name: '200 м',
    km: 0.2,
    t: {
      'msmk': 20.5,
      'ms': 21.4,
      'kms': 22.24,
      'r1': 23.44,
      'r2': 24.54,
      'r3': 26.24,
      'y1': 28.24,
      'y2': 30.74,
      'y3': 34.24,
    },
  ),
  _DistNorm(
    name: '300 м',
    km: 0.3,
    t: {
      'kms': 34.74,
      'r1': 36.44,
      'r2': 38.94,
      'r3': 41.84,
      'y1': 45.44,
      'y2': 49.24,
      'y3': 53.24,
    },
  ),
  _DistNorm(
    name: '400 м',
    km: 0.4,
    t: {
      'msmk': 45.5,
      'ms': 47.14,
      'kms': 49.74,
      'r1': 52.24,
      'r2': 56.24,
      'r3': 60.24,
      'y1': 65.24,
      'y2': 70.74,
      'y3': 76.44,
    },
  ),
  _DistNorm(
    name: '600 м',
    km: 0.6,
    t: {
      'kms': 81.74,
      'r1': 86.74,
      'r2': 92.74,
      'r3': 99.74,
      'y1': 106.74,
      'y2': 113.74,
      'y3': 124.24,
    },
  ),
  _DistNorm(
    name: '800 м',
    km: 0.8,
    t: {
      'msmk': 106.2,
      'ms': 109.3,
      'kms': 114.74,
      'r1': 121.24,
      'r2': 130.24,
      'r3': 140.24,
      'y1': 151.24,
      'y2': 163.24,
      'y3': 178.24,
    },
  ),
  _DistNorm(
    name: '1000 м',
    km: 1.0,
    t: {
      'ms': 142.24,
      'kms': 148.24,
      'r1': 157.24,
      'r2': 169.24,
      'r3': 183.24,
      'y1': 198.24,
      'y2': 215.24,
      'y3': 234.24,
    },
  ),
  _DistNorm(
    name: '1500 м',
    km: 1.5,
    t: {
      'msmk': 217.0,
      'ms': 226.1,
      'kms': 236.94,
      'r1': 249.94,
      'r2': 265.74,
      'r3': 285.24,
      'y1': 310.24,
      'y2': 330.24,
      'y3': 370.24,
    },
  ),
  _DistNorm(
    name: '1 миля',
    km: 1.60934,
    t: {'ms': 243.0, 'kms': 258.74, 'r1': 270.24, 'r2': 292.24, 'r3': 319.24},
  ),
  _DistNorm(
    name: '3000 м',
    km: 3.0,
    t: {
      'msmk': 472.24,
      'ms': 484.24,
      'kms': 510.24,
      'r1': 540.24,
      'r2': 580.24,
      'r3': 630.24,
      'y1': 680.24,
      'y2': 730.24,
      'y3': 800.24,
    },
  ),
  _DistNorm(
    name: '5000 м',
    km: 5.0,
    t: {
      'msmk': 807.0,
      'ms': 846.0,
      'kms': 890.24,
      'r1': 955.24,
      'r2': 1020.24,
      'r3': 1085.24,
      'y1': 1150.24,
      'y2': 1250.24,
    },
  ),
  _DistNorm(
    name: '10000 м',
    km: 10.0,
    t: {
      'msmk': 1680.0,
      'ms': 1760.0,
      'kms': 1870.24,
      'r1': 2000.24,
      'r2': 2150.24,
      'r3': 2320.24,
    },
  ),
  _DistNorm(
    name: '15 км (шоссе)',
    km: 15.0,
    t: {'kms': 2940, 'r1': 3120, 'r2': 3360, 'r3': 3600},
  ),
  _DistNorm(
    name: 'Полумарафон (21.0975 км)',
    km: 21.0975,
    t: {
      'msmk': 3690,
      'ms': 3900,
      'kms': 4230,
      'r1': 4560,
      'r2': 4890,
      'r3': 5280,
    },
  ),
  _DistNorm(
    name: 'Марафон (42.195 км)',
    km: 42.195,
    t: {
      'msmk': 7920,
      'ms': 8400,
      'kms': 9000,
      'r1': 9600,
      'r2': 10200,
      'r3': 11400,
    },
  ),
  _DistNorm(
    name: '100 км',
    km: 100.0,
    t: {
      'msmk': 23940,
      'ms': 24960,
      'kms': 26100,
      'r1': 27600,
      'r2': 29400,
      'r3': 31500,
    },
  ),
  _DistNorm(
    name: '24 часа',
    isKmMin: true,
    t: {
      'msmk': 260.0,
      'ms': 245.0,
      'kms': 225.0,
      'r1': 200.0,
      'r2': 170.0,
      'r3': 135.0,
    },
  ),
];

const _normsWomen = <_DistNorm>[
  _DistNorm(
    name: '60 м',
    km: 0.06,
    t: {
      'msmk': 7.22,
      'ms': 7.5,
      'kms': 7.74,
      'r1': 8.04,
      'r2': 8.54,
      'r3': 9.04,
      'y1': 9.54,
      'y2': 10.04,
      'y3': 10.64,
    },
  ),
  _DistNorm(
    name: '100 м',
    km: 0.1,
    t: {
      'msmk': 11.25,
      'ms': 11.75,
      'kms': 12.34,
      'r1': 12.94,
      'r2': 13.74,
      'r3': 14.44,
      'y1': 15.34,
      'y2': 16.34,
      'y3': 17.44,
    },
  ),
  _DistNorm(
    name: '200 м',
    km: 0.2,
    t: {
      'msmk': 22.94,
      'ms': 24.0,
      'kms': 25.34,
      'r1': 26.74,
      'r2': 28.74,
      'r3': 30.74,
      'y1': 32.74,
      'y2': 35.24,
      'y3': 38.24,
    },
  ),
  _DistNorm(
    name: '300 м',
    km: 0.3,
    t: {
      'kms': 40.34,
      'r1': 42.44,
      'r2': 44.64,
      'r3': 47.84,
      'y1': 50.54,
      'y2': 53.74,
      'y3': 57.44,
    },
  ),
  _DistNorm(
    name: '400 м',
    km: 0.4,
    t: {
      'msmk': 51.5,
      'ms': 54.0,
      'kms': 57.24,
      'r1': 60.24,
      'r2': 64.44,
      'r3': 70.24,
      'y1': 75.24,
      'y2': 81.24,
      'y3': 87.24,
    },
  ),
  _DistNorm(
    name: '600 м',
    km: 0.6,
    t: {
      'kms': 95.24,
      'r1': 99.74,
      'r2': 108.74,
      'r3': 118.24,
      'y1': 128.24,
      'y2': 138.24,
      'y3': 148.24,
    },
  ),
  _DistNorm(
    name: '800 м',
    km: 0.8,
    t: {
      'msmk': 120.75,
      'ms': 125.5,
      'kms': 134.24,
      'r1': 145.24,
      'r2': 156.24,
      'r3': 168.24,
      'y1': 181.24,
      'y2': 196.24,
      'y3': 215.24,
    },
  ),
  _DistNorm(
    name: '1000 м',
    km: 1.0,
    t: {
      'ms': 165.24,
      'kms': 176.24,
      'r1': 187.24,
      'r2': 201.24,
      'r3': 217.24,
      'y1': 234.24,
      'y2': 254.24,
      'y3': 285.24,
    },
  ),
  _DistNorm(
    name: '1500 м',
    km: 1.5,
    t: {
      'msmk': 245.5,
      'ms': 258.24,
      'kms': 278.24,
      'r1': 297.24,
      'r2': 319.24,
      'r3': 345.24,
      'y1': 376.24,
      'y2': 410.24,
      'y3': 450.24,
    },
  ),
  _DistNorm(
    name: '1 миля',
    km: 1.60934,
    t: {'ms': 279.24, 'kms': 298.24, 'r1': 320.24, 'r2': 344.24, 'r3': 373.24},
  ),
  _DistNorm(
    name: '3000 м',
    km: 3.0,
    t: {
      'msmk': 530.24,
      'ms': 553.24,
      'kms': 600.24,
      'r1': 653.24,
      'r2': 713.24,
      'r3': 778.24,
      'y1': 843.24,
      'y2': 910.24,
      'y3': 990.24,
    },
  ),
  _DistNorm(
    name: '5000 м',
    km: 5.0,
    t: {
      'msmk': 920.24,
      'ms': 965.24,
      'kms': 1040.24,
      'r1': 1125.24,
      'r2': 1220.24,
      'r3': 1325.24,
      'y1': 1440.24,
      'y2': 1565.24,
    },
  ),
  _DistNorm(
    name: '10000 м',
    km: 10.0,
    t: {
      'msmk': 1910.24,
      'ms': 2028.24,
      'kms': 2220.24,
      'r1': 2400.24,
      'r2': 2620.24,
      'r3': 2870.24,
    },
  ),
  _DistNorm(
    name: '15 км (шоссе)',
    km: 15.0,
    t: {'kms': 3540, 'r1': 3720, 'r2': 4020, 'r3': 4380},
  ),
  _DistNorm(
    name: 'Полумарафон (21.0975 км)',
    km: 21.0975,
    t: {
      'msmk': 4260,
      'ms': 4540,
      'kms': 5100,
      'r1': 5670,
      'r2': 6270,
      'r3': 6900,
    },
  ),
  _DistNorm(
    name: 'Марафон (42.195 км)',
    km: 42.195,
    t: {
      'msmk': 9000,
      'ms': 9600,
      'kms': 10800,
      'r1': 12120,
      'r2': 13680,
      'r3': 15000,
    },
  ),
  _DistNorm(
    name: '100 км',
    km: 100.0,
    t: {
      'msmk': 27600,
      'ms': 28800,
      'kms': 30300,
      'r1': 32100,
      'r2': 34200,
      'r3': 36600,
    },
  ),
  _DistNorm(
    name: '24 часа',
    isKmMin: true,
    t: {
      'msmk': 235.0,
      'ms': 216.0,
      'kms': 190.0,
      'r1': 165.0,
      'r2': 145.0,
      'r3': 130.0,
    },
  ),
];

String _pad2(int n) => n.toString().padLeft(2, '0');

String _fmtTime(double totalSec) {
  final s = totalSec < 0 ? 0.0 : (totalSec * 100).round() / 100;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  final secWhole = sec.floor();
  final frac = ((sec - secWhole) * 100).round();
  final fracStr = frac > 0 ? ',${_pad2(frac)}' : '';
  if (h > 0) return '$h:${_pad2(m)}:${_pad2(secWhole)}$fracStr';
  if (m > 0) return '$m:${_pad2(secWhole)}$fracStr';
  return '$secWhole$fracStr';
}

double? _paceForThreshold(_DistNorm d, double threshold) {
  if (d.isKmMin) return 86400 / threshold;
  if (d.km == null) return null;
  return threshold / d.km!;
}

class _RankResult {
  final String? achieved;
  final String? nextKey; // лучший следующий разряд (для мотивации) или worst, если не выполнен
  final double gap;
  final bool isAchieved;
  const _RankResult({
    this.achieved,
    this.nextKey,
    required this.gap,
    required this.isAchieved,
  });
}

class _RunningNormsScreenState extends State<RunningNormsScreen> {
  String _gender = 'men';
  int _distIndex = 14; // Полумарафон по умолчанию — как в примере веб-версии
  final _t0Ctrl = TextEditingController();
  final _t1Ctrl = TextEditingController();
  final _t2Ctrl = TextEditingController();
  final _kmCtrl = TextEditingController();
  String? _error;
  _RankResult? _result;

  List<_DistNorm> get _norms => _gender == 'men' ? _normsMen : _normsWomen;
  _DistNorm get _dist => _norms[_distIndex];

  @override
  void dispose() {
    _t0Ctrl.dispose();
    _t1Ctrl.dispose();
    _t2Ctrl.dispose();
    _kmCtrl.dispose();
    super.dispose();
  }

  void _resetInputs() {
    _t0Ctrl.clear();
    _t1Ctrl.clear();
    _t2Ctrl.clear();
    _kmCtrl.clear();
    setState(() {
      _error = null;
      _result = null;
    });
  }

  void _calc() {
    FocusScope.of(context).unfocus();
    final d = _dist;
    double value;
    if (d.isKmMin) {
      final v = double.tryParse(_kmCtrl.text.replaceAll(',', '.'));
      if (v == null || v <= 0) {
        setState(() {
          _error = 'Укажите пройденную дистанцию.';
          _result = null;
        });
        return;
      }
      value = v;
    } else {
      final v0 = double.tryParse(_t0Ctrl.text.replaceAll(',', '.')) ?? 0;
      final v1 = double.tryParse(_t1Ctrl.text.replaceAll(',', '.')) ?? 0;
      final v2 = double.tryParse(_t2Ctrl.text.replaceAll(',', '.')) ?? 0;
      value = d.isFine ? (v0 * 60 + v1 + v2 / 100) : (v0 * 3600 + v1 * 60 + v2);
      if (value <= 0) {
        setState(() {
          _error = 'Укажите ваш результат.';
          _result = null;
        });
        return;
      }
    }

    String? achieved;
    for (final key in _rankOrder) {
      final threshold = d.t[key];
      if (threshold == null) continue;
      final passes = d.isKmMin ? value >= threshold : value <= threshold;
      if (passes) {
        achieved = key;
        break;
      }
    }

    setState(() {
      _error = null;
      if (achieved != null) {
        final idx = _rankOrder.indexOf(achieved);
        String? nextKey;
        for (var j = idx - 1; j >= 0; j--) {
          if (d.t[_rankOrder[j]] != null) {
            nextKey = _rankOrder[j];
            break;
          }
        }
        final gap = nextKey == null
            ? 0.0
            : (d.isKmMin ? d.t[nextKey]! - value : value - d.t[nextKey]!);
        _result = _RankResult(
          achieved: achieved,
          nextKey: nextKey,
          gap: gap,
          isAchieved: true,
        );
      } else {
        String? worstKey;
        for (var k = _rankOrder.length - 1; k >= 0; k--) {
          if (d.t[_rankOrder[k]] != null) {
            worstKey = _rankOrder[k];
            break;
          }
        }
        final gap = worstKey == null
            ? 0.0
            : (d.isKmMin ? d.t[worstKey]! - value : value - d.t[worstKey]!);
        _result = _RankResult(
          achieved: null,
          nextKey: worstKey,
          gap: gap,
          isAchieved: false,
        );
      }
    });
  }

  static const _faqData = [
    (
      'Что такое ЕВСК?',
      'Единая всероссийская спортивная классификация — официальный документ, по которому в России присваиваются спортивные звания и разряды во всех видах спорта, включая бег на всех дистанциях от 60 м до марафона.',
    ),
    (
      'Нужно ли официально подтверждать результат для получения разряда?',
      'Да. Результат должен быть показан на официальных соревнованиях, включённых в календарный план, и запротоколирован судейской коллегией. Пробежать дистанцию в нужном темпе с личным GPS-треком для присвоения разряда недостаточно.',
    ),
    (
      'Разряды одинаковы для мужчин и женщин?',
      'Нет, нормативы времени для одного и того же разряда отличаются по полу на всех дистанциях.',
    ),
    (
      'Что если результат показан не на официальных соревнованиях?',
      'Для официального разряда он не засчитывается — но это не значит, что результат бесполезен. AI-тренер отслеживает прогресс по любым вашим тренировкам и забегам, независимо от того, официальные они или нет.',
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
            toolTag(c, Icons.military_tech_outlined, 'КАЛЬКУЛЯТОР РАЗРЯДА'),
            const SizedBox(height: 16),
            Text(
              'Нормативы разрядов по бегу',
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
                  'По официальной ЕВСК',
                  style: TextStyle(fontSize: 13, color: c.text3),
                ),
              ],
            ),
            const SizedBox(height: 20),
            toolIntroBox(
              c,
              'Выберите пол и дистанцию, введите свой результат — калькулятор покажет, какой спортивный разряд он даёт, по действующей Единой всероссийской спортивной классификации (ЕВСК).',
            ),
            const SizedBox(height: 24),
            _calcCard(c),
            const SizedBox(height: 32),
            ...toolFaqItems(context, c, _faqData),
            const SizedBox(height: 16),
            toolCtaBlock(
              c,
              title: 'Хотите тренироваться на конкретный разряд?',
              body: 'AI-тренер построит план тренировок под целевой результат — с учётом вашей текущей формы и истории пробежек.',
              buttonText: 'Построить план бесплатно →',
              utmCampaign: 'normativy-bega',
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
        Row(
          children: [
            Expanded(child: _genderBtn(c, 'Мужчины', 'men')),
            const SizedBox(width: 8),
            Expanded(child: _genderBtn(c, 'Женщины', 'women')),
          ],
        ),
        const SizedBox(height: 20),
        toolFieldLabel(c, 'ДИСТАНЦИЯ'),
        DropdownButtonFormField<int>(
          initialValue: _distIndex,
          decoration: toolFieldDecoration(c),
          dropdownColor: c.surface,
          style: TextStyle(color: c.text, fontSize: 15),
          items: [
            for (var i = 0; i < _norms.length; i++)
              DropdownMenuItem(value: i, child: Text(_norms[i].name)),
          ],
          onChanged: (v) {
            setState(() => _distIndex = v!);
            _resetInputs();
          },
        ),
        const SizedBox(height: 20),
        if (_dist.isKmMin) ...[
          toolFieldLabel(c, 'ДИСТАНЦИЯ ЗА 24 ЧАСА (КМ)'),
          TextField(
            controller: _kmCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: toolFieldDecoration(c).copyWith(hintText: 'напр. 180'),
            style: TextStyle(color: c.text, fontSize: 15),
          ),
        ] else ...[
          toolFieldLabel(c, 'ВАШ РЕЗУЛЬТАТ'),
          toolTimeInputRow(
            c,
            hCtrl: _t0Ctrl,
            mCtrl: _t1Ctrl,
            sCtrl: _t2Ctrl,
            labels: _dist.isFine
                ? const ['минуты', 'секунды', 'сотые']
                : const ['часы', 'минуты', 'секунды'],
          ),
        ],
        const SizedBox(height: 20),
        toolCalcButton(c, 'Определить разряд', _calc),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: c.red, fontSize: 13)),
        ],
        if (_result != null) ...[
          const SizedBox(height: 20),
          _resultHero(c, _result!),
          const SizedBox(height: 16),
          _breakdownTable(c),
        ],
      ],
    ),
  );

  Widget _genderBtn(AppColors c, String label, String value) {
    final active = _gender == value;
    return GestureDetector(
      onTap: () {
        setState(() => _gender = value);
        _resetInputs();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? c.brand : c.surface2,
          border: Border.all(color: active ? c.brand : c.border2),
          borderRadius: BorderRadius.circular(AppRadius.r),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
            color: active ? Colors.white : c.text2,
          ),
        ),
      ),
    );
  }

  Widget _resultHero(AppColors c, _RankResult r) {
    final gapText = _dist.isKmMin
        ? '${r.gap.toStringAsFixed(1)} км'
        : _fmtTime(r.gap);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: r.isAchieved
            ? LinearGradient(colors: [c.brand, const Color(0xFFFF6B35)])
            : null,
        color: r.isAchieved ? null : c.surface2,
        border: r.isAchieved ? null : Border.all(color: c.border),
        borderRadius: BorderRadius.circular(AppRadius.rLg),
      ),
      child: Column(
        children: [
          Text(
            'ВАШ РАЗРЯД',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: r.isAchieved
                  ? Colors.white.withValues(alpha: 0.85)
                  : c.text3,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            r.isAchieved ? _rankLabels[r.achieved]! : 'Норматив не выполнен',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: r.isAchieved ? Colors.white : c.text,
            ),
          ),
          if (r.nextKey != null) ...[
            const SizedBox(height: 8),
            Text(
              r.isAchieved
                  ? 'До разряда «${_rankLabels[r.nextKey]}» не хватает: $gapText'
                  : 'До разряда «${_rankLabels[r.nextKey]}» не хватает: $gapText',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: r.isAchieved
                    ? Colors.white.withValues(alpha: 0.85)
                    : c.text2,
              ),
            ),
          ] else if (r.isAchieved) ...[
            const SizedBox(height: 8),
            Text(
              'Это высший разряд на этой дистанции!',
              style: TextStyle(
                fontSize: 13,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _breakdownTable(AppColors c) {
    final d = _dist;
    final rows = <List<String>>[];
    final highlightRow = <bool>[];
    for (final key in _rankOrder) {
      final threshold = d.t[key];
      if (threshold == null) continue;
      final display = d.isKmMin
          ? '${threshold.toStringAsFixed(1)} км'
          : _fmtTime(threshold);
      final pace = _paceForThreshold(d, threshold);
      final paceCell = pace != null ? '${_fmtTime(pace)} /км' : '—';
      rows.add([_rankLabels[key]!, display, paceCell]);
      highlightRow.add(key == _result?.achieved);
    }

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(AppRadius.rMd),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        children: [
          TableRow(
            decoration: BoxDecoration(color: c.surface2),
            children: ['Разряд', 'Норматив', 'Темп/км']
                .map(
                  (h) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Text(
                      h,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: c.text3,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          for (var i = 0; i < rows.length; i++)
            TableRow(
              decoration: BoxDecoration(
                color: highlightRow[i] ? c.brandLight : null,
                border: Border(top: BorderSide(color: c.border)),
              ),
              children: rows[i]
                  .map(
                    (cell) => Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Text(
                        cell,
                        style: TextStyle(
                          fontSize: 13,
                          color: highlightRow[i] ? c.text : c.text2,
                          fontWeight: highlightRow[i]
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }
}
