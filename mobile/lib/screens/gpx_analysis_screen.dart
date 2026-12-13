import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' hide Path;

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/tool_ui.dart';

/// Анализатор GPX/FIT — перенос frontend-v2/public/tools/analiz-gpx-fit/index.html.
/// Вся "умная" логика (парсинг GPX/FIT, детекция интервалов/типа/decoupling)
/// уже посчитана на бэкенде (/api/tools/analyze) — здесь только загрузка файла
/// и рендер готовых фактов. Карта (flutter_map, те же тайлы CartoDB Voyager,
/// та же раскраска сегментов по квантилям темпа) и графики (CustomPainter —
/// та же математика viewBox 0..800x0..160, что и SVG-версия в вебе) перенесены
/// полностью, наравне с плитками статистики, нарративом, сплитами и повторами.
class GpxAnalysisScreen extends StatefulWidget {
  final VoidCallback onToggleTheme;
  const GpxAnalysisScreen({super.key, required this.onToggleTheme});

  @override
  State<GpxAnalysisScreen> createState() => _GpxAnalysisScreenState();
}

const _maxFileBytes = 15 * 1024 * 1024;
const _analyzeUrl = 'https://airunningcoach.pro/api/tools/analyze';

class _GpxAnalysisScreenState extends State<GpxAnalysisScreen> {
  PlatformFile? _file;
  int? _fileSize;
  String? _error;
  bool _analyzing = false;
  Map<String, dynamic>? _data;

  Future<void> _pickFile() async {
    setState(() => _error = null);
    // file_picker v12: FilePicker.pickFiles() — статический метод напрямую на
    // FilePicker (раньше был через FilePicker.platform); withData убран —
    // байты теперь читаются лениво через PlatformFile.readAsBytes().
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['gpx', 'fit'],
    );
    if (result.isEmpty) return;
    final f = result.single;
    final lower = f.name.toLowerCase();
    if (!lower.endsWith('.gpx') && !lower.endsWith('.fit')) {
      setState(() => _error = 'Поддерживаются только файлы .gpx и .fit');
      return;
    }
    final size = await f.length();
    if (size > _maxFileBytes) {
      setState(() => _error = 'Файл слишком большой (максимум 15 МБ)');
      return;
    }
    setState(() {
      _file = f;
      _fileSize = size;
      _data = null;
    });
  }

  void _clearFile() => setState(() {
    _file = null;
    _fileSize = null;
    _data = null;
    _error = null;
  });

  Future<void> _analyze() async {
    final f = _file;
    if (f == null) return;
    setState(() {
      _analyzing = true;
      _error = null;
      _data = null;
    });
    try {
      final bytes = await f.readAsBytes();
      final request = http.MultipartRequest('POST', Uri.parse(_analyzeUrl));
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: f.name),
      );
      final streamed = await request.send().timeout(
        const Duration(seconds: 45),
      );
      final response = await http.Response.fromStream(streamed);
      final body = response.body.isNotEmpty ? jsonDecode(response.body) : null;
      if (response.statusCode != 200) {
        final detail = body is Map ? body['detail'] : null;
        throw Exception(
          detail is String ? detail : 'Не удалось разобрать файл.',
        );
      }
      setState(() => _data = body as Map<String, dynamic>);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      setState(() => _analyzing = false);
    }
  }

  static const _faqData = [
    (
      'Какие форматы файлов поддерживает анализатор?',
      'GPX (открытый XML-формат, экспортируется большинством GPS-часов и приложений — Suunto, Strava-экспорт) и FIT (бинарный формат Garmin, используется также в часах Coros и некоторых моделях Polar).',
    ),
    (
      'Как анализатор определяет — бег это или ходьба?',
      'По каскаду сигналов от самого надёжного к самому грубому: сначала метка типа тренировки из самого файла, если её нет — каденс (у бега есть фаза полёта, поэтому даже медленный бег держит заметно более высокий каденс, чем ходьба), и только если ни то ни другое не помогло — темп.',
    ),
    (
      'Как находятся интервалы в тренировке?',
      'Трек разбивается на 50-метровые отрезки, темп кластеризуется на «быстрые» и «медленные» сегменты, короткие случайные всплески (светофор, GPS-шум) статистически отсеиваются, а просадки темпа внутри одного повтора отличаются от настоящего отдыха между интервалами по пульсу и длине отрезка.',
    ),
    (
      'Сохраняется ли загруженный файл на сервере?',
      'Нет. Файл разбирается сразу при загрузке и не сохраняется — после ответа сервера от него не остаётся ничего, кроме посчитанных цифр, которые вы видите на экране.',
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
            toolTag(c, Icons.file_upload_outlined, 'АНАЛИЗАТОР ФАЙЛОВ'),
            const SizedBox(height: 16),
            Text(
              'Анализатор GPX и FIT-файлов',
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
                  'Обработка за секунды',
                  style: TextStyle(fontSize: 13, color: c.text3),
                ),
                const SizedBox(width: 14),
                Icon(Icons.verified_user_outlined, size: 14, color: c.brand),
                const SizedBox(width: 4),
                Text(
                  'Файл не сохраняется',
                  style: TextStyle(fontSize: 13, color: c.text3),
                ),
              ],
            ),
            const SizedBox(height: 20),
            toolIntroBox(
              c,
              'Загрузите трек, экспортированный из Garmin, Coros, Suunto или Strava (.gpx или .fit) — покажем дистанцию, время, темп, пульс, каденс, набор высоты и сплиты по километрам.',
            ),
            const SizedBox(height: 24),
            _uploadCard(c),
            if (_data != null) ...[
              const SizedBox(height: 24),
              _resultSection(c, _data!),
            ],
            const SizedBox(height: 32),
            ...toolFaqItems(context, c, _faqData),
            const SizedBox(height: 16),
            toolCtaBlock(
              c,
              title: 'Это только базовый анализ',
              body: 'AI-тренер разбирает историю всех ваших пробежек, находит закономерности и строит план тренировок под вашу цель — не разовый анализ, а постоянное сопровождение.',
              buttonText: 'Загрузить пробежки в AI-тренер →',
              utmCampaign: 'analiz-gpx-fit',
            ),
          ],
        ),
      ),
    );
  }

  Widget _uploadCard(AppColors c) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: c.surface,
      border: Border.all(color: c.border),
      borderRadius: BorderRadius.circular(AppRadius.rLg),
    ),
    child: Column(
      children: [
        if (_file == null)
          InkWell(
            onTap: _pickFile,
            borderRadius: BorderRadius.circular(AppRadius.rLg),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
              decoration: BoxDecoration(
                color: c.surface2,
                border: Border.all(color: c.border2, width: 2),
                borderRadius: BorderRadius.circular(AppRadius.rLg),
              ),
              child: Column(
                children: [
                  Icon(Icons.cloud_upload_outlined, size: 34, color: c.brand),
                  const SizedBox(height: 14),
                  Text(
                    'Нажмите, чтобы выбрать файл',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: c.text,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '.GPX или .FIT · максимум 15 МБ',
                    style: TextStyle(fontSize: 12, color: c.text3),
                  ),
                ],
              ),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: c.surface2,
              border: Border.all(color: c.border),
              borderRadius: BorderRadius.circular(AppRadius.rMd),
            ),
            child: Row(
              children: [
                Icon(Icons.description_outlined, color: c.brand, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${_file!.name} · ${((_fileSize ?? 0) / 1024).toStringAsFixed(0)} КБ',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: c.text,
                    ),
                  ),
                ),
                InkWell(
                  onTap: _clearFile,
                  child: Icon(Icons.close, size: 18, color: c.text3),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        toolCalcButton(
          c,
          'Анализировать пробежку',
          (_file != null && !_analyzing) ? _analyze : () {},
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: c.red, fontSize: 13)),
        ],
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 12, color: c.green),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Файл обрабатывается и сразу удаляется — мы его не сохраняем.',
                style: TextStyle(fontSize: 11, color: c.text3),
              ),
            ),
          ],
        ),
        if (_analyzing) ...[
          const SizedBox(height: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: c.brand,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Разбираем трек...',
                style: TextStyle(
                  color: c.text2,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _resultSection(AppColors c, Map<String, dynamic> data) {
    final analysis = data['analysis'] as Map<String, dynamic>?;
    final splits = (data['splits'] as List?)?.cast<dynamic>();
    final trackPoints = (data['track_points'] as List?)?.cast<dynamic>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _statGrid(c, data, analysis),
        if (analysis != null) ...[
          const SizedBox(height: 16),
          _narrativeCard(c, analysis, splits),
        ],
        if (trackPoints != null && trackPoints.length >= 2) ...[
          const SizedBox(height: 20),
          _mapSection(c, trackPoints),
        ],
        if (analysis != null && analysis['intervals'] != null) ...[
          const SizedBox(height: 20),
          _intervalsTable(c, analysis['intervals'] as Map<String, dynamic>),
        ],
        if (trackPoints != null && trackPoints.length >= 2) ...[
          const SizedBox(height: 20),
          _chartsSection(c, trackPoints, analysis),
        ],
        if (splits != null && splits.isNotEmpty) ...[
          const SizedBox(height: 20),
          _splitsTable(c, splits),
        ],
      ],
    );
  }

  // ── Карта ────────────────────────────────────────────────────────────────
  // Перенос renderMap() — та же раскраска сегментов по квантилям темпа (20/40/
  // 60/80-й процентили), те же тайлы CartoDB Voyager, старт/финиш кружками.
  Widget _mapSection(AppColors c, List<dynamic> rawPoints) {
    final pts = rawPoints.cast<Map<String, dynamic>>();
    final latLngs = pts
        .map(
          (p) => LatLng(
            (p['lat'] as num).toDouble(),
            (p['lon'] as num).toDouble(),
          ),
        )
        .toList();

    final segPaces = <double?>[null];
    final paces = <double>[];
    for (var i = 1; i < pts.length; i++) {
      final dDistKm =
          (pts[i]['dist'] as num).toDouble() -
          (pts[i - 1]['dist'] as num).toDouble();
      final dTsec =
          ((pts[i]['t'] as num?) ?? 0).toDouble() -
          ((pts[i - 1]['t'] as num?) ?? 0).toDouble();
      final pace = (dTsec > 0 && dDistKm > 0) ? (dTsec / 60) / dDistKm : null;
      segPaces.add(pace);
      if (pace != null) paces.add(pace);
    }
    paces.sort();
    double quantile(double q) => paces.isEmpty
        ? 0
        : paces[min(paces.length - 1, (q * paces.length).floor())];
    final q20 = quantile(0.2),
        q40 = quantile(0.4),
        q60 = quantile(0.6),
        q80 = quantile(0.8);
    const ramp = [
      Color(0xFFC2440E),
      Color(0xFFF85C1E),
      Color(0xFFF8834B),
      Color(0xFFFBB489),
      Color(0xFFFDE4D3),
    ];
    Color bucketColor(double? p) {
      if (p == null) return ramp[2];
      if (p <= q20) return ramp[0];
      if (p <= q40) return ramp[1];
      if (p <= q60) return ramp[2];
      if (p <= q80) return ramp[3];
      return ramp[4];
    }

    final segments = <Polyline>[
      for (var j = 1; j < pts.length; j++)
        Polyline(
          points: [latLngs[j - 1], latLngs[j]],
          color: bucketColor(segPaces[j]),
          strokeWidth: 4,
        ),
    ];

    return Container(
      height: 280,
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(AppRadius.rLg),
      ),
      clipBehavior: Clip.antiAlias,
      child: FlutterMap(
        options: MapOptions(
          initialCameraFit: CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(latLngs),
            padding: const EdgeInsets.all(24),
          ),
          // Карта живёт внутри вертикального ListView результатов — с полным
          // InteractiveFlag.all одиночный свайп по карте перетягивал бы её
          // саму (drag/pinchMove), а не скроллил страницу, и пролистнуть
          // результаты дальше можно было бы только мимо карты. Оставляем
          // только жесты, которые не конкурируют с вертикальным скроллом
          // одним пальцем — zoom двумя пальцами и по двойному тапу.
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom,
          ),
        ),
        children: [
          TileLayer(
            // CartoDB закрыл бесплатный доступ к rastertiles/voyager без API-ключа
            // (тайлы теперь приходят с водяным знаком "API KEY REQUIRED" —
            // тот же URL используется и в веб-версии инструмента, это уже
            // сломано и там). Пока нет решения по ключу — OSM-тайлы, без
            // ключа, но с уважением к их usage policy (лёгкая нагрузка,
            // честный User-Agent).
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.airunningcoach.airunningcoach_mobile',
          ),
          PolylineLayer(polylines: segments),
          CircleLayer(
            circles: [
              CircleMarker(
                point: latLngs.first,
                radius: 7,
                color: const Color(0xFF16A34A),
                borderColor: Colors.white,
                borderStrokeWidth: 2,
              ),
              CircleMarker(
                point: latLngs.last,
                radius: 7,
                color: const Color(0xFFDC2626),
                borderColor: Colors.white,
                borderStrokeWidth: 2,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Графики ──────────────────────────────────────────────────────────────
  // Перенос renderChart() — та же математика (viewBox 0..800x0..160 в вебе,
  // здесь — реальные пиксели виджета), тот же принцип: точки без данных не
  // рисуем вовсе, если валидных точек < 2 — график не показываем.
  Widget _chartsSection(
    AppColors c,
    List<dynamic> rawPoints,
    Map<String, dynamic>? a,
  ) {
    final pts = rawPoints.cast<Map<String, dynamic>>();
    final fastBands = <(double, double)>[
      if (a?['intervals'] != null)
        for (final s
            in ((a!['intervals'] as Map)['segments'] as List)
                .cast<Map<String, dynamic>>())
          if (s['cls'] == 'fast')
            ((s['from_m'] as num).toDouble(), (s['to_m'] as num).toDouble()),
    ];

    final pacePoints = <(double, double?)>[(0, null)];
    for (var i = 1; i < pts.length; i++) {
      final dDistKm =
          (pts[i]['dist'] as num).toDouble() -
          (pts[i - 1]['dist'] as num).toDouble();
      final dTsec =
          ((pts[i]['t'] as num?) ?? 0).toDouble() -
          ((pts[i - 1]['t'] as num?) ?? 0).toDouble();
      final pace = (dTsec > 0 && dDistKm > 0) ? (dTsec / 60) / dDistKm : null;
      pacePoints.add(((pts[i]['dist'] as num).toDouble() * 1000, pace));
    }
    final elePoints = pts
        .map(
          (p) => (
            (p['dist'] as num).toDouble() * 1000,
            (p['ele'] as num?)?.toDouble(),
          ),
        )
        .toList();
    final hrPoints = pts
        .map(
          (p) => (
            (p['dist'] as num).toDouble() * 1000,
            (p['hr'] as num?)?.toDouble(),
          ),
        )
        .toList();
    final cadPoints = pts
        .map(
          (p) => (
            (p['dist'] as num).toDouble() * 1000,
            (p['cad'] as num?)?.toDouble(),
          ),
        )
        .toList();

    final charts = <Widget>[
      _lineChart(
        c,
        'Темп',
        'мин/км',
        pacePoints,
        c.brand,
        invert: true,
        bands: fastBands,
        fmtY: _fmtPace,
      ),
      if (elePoints.any((p) => p.$2 != null))
        _lineChart(c, 'Высота', 'м', elePoints, const Color(0xFF10B981)),
      if (hrPoints.any((p) => p.$2 != null))
        _lineChart(c, 'Пульс', 'уд/мин', hrPoints, c.red, bands: fastBands),
      if (cadPoints.any((p) => p.$2 != null))
        _lineChart(
          c,
          'Каденс',
          'шаг/мин',
          cadPoints,
          const Color(0xFF2563EB),
          bands: fastBands,
        ),
    ];
    if (charts.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final ch in charts)
          Padding(padding: const EdgeInsets.only(bottom: 20), child: ch),
      ],
    );
  }

  Widget _lineChart(
    AppColors c,
    String title,
    String unit,
    List<(double, double?)> points,
    Color color, {
    bool invert = false,
    List<(double, double)> bands = const [],
    String Function(double)? fmtY,
  }) {
    final valid = points.where((p) => p.$2 != null && p.$2!.isFinite).toList();
    if (valid.length < 2) return const SizedBox.shrink();
    final totalX = points.isNotEmpty ? points.last.$1 : 1.0;
    final ys = valid.map((p) => p.$2!).toList();
    final yMin = ys.reduce(min), yMax = ys.reduce(max);
    final fmt = fmtY ?? (v) => v.round().toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: c.text,
              ),
            ),
            const SizedBox(width: 8),
            Text(unit, style: TextStyle(fontSize: 11, color: c.text3)),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 140,
          width: double.infinity,
          child: CustomPaint(
            painter: _LineChartPainter(
              valid: valid,
              totalX: totalX,
              yMin: yMin,
              yMax: yMax,
              color: color,
              invert: invert,
              bands: bands,
              gridColor: c.border,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Порядок меток (max слева, min справа) — как в вебе, не зависит от invert;
            // invert влияет только на то, где на графике рисуется линия, не на подписи.
            Text(fmt(yMax), style: TextStyle(fontSize: 10, color: c.text3)),
            Text(
              '0 — ${(totalX / 1000).toStringAsFixed(1)} км',
              style: TextStyle(fontSize: 10, color: c.text3),
            ),
            Text(fmt(yMin), style: TextStyle(fontSize: 10, color: c.text3)),
          ],
        ),
      ],
    );
  }

  Widget _statGrid(
    AppColors c,
    Map<String, dynamic> data,
    Map<String, dynamic>? a,
  ) {
    final distance = data['distance_km'] as num?;
    final duration = data['duration_min'] as num?;
    final avgPace = (data['avg_pace'] as num?)?.toDouble();
    final avgHr = data['avg_heart_rate'] as num?;
    final maxHr = data['max_heart_rate'] as num?;
    final cadence = data['avg_cadence'] as num?;
    final elevation = data['elevation_gain'] as num?;
    final pauses = a?['pauses'] as Map<String, dynamic>?;
    final pausesCount = pauses?['count'] as num?;

    final tiles = <(String, String, String)>[
      ('ДИСТАНЦИЯ', distance != null ? distance.toStringAsFixed(2) : '—', 'км'),
      ('ВРЕМЯ', duration != null ? _fmtDuration(duration) : '—', ''),
      ('СРЕДНИЙ ТЕМП', _fmtPaceOrDash(avgPace), '/км'),
      (
        'СРЕДНИЙ ПУЛЬС',
        avgHr?.toString() ?? '—',
        avgHr != null ? 'уд/мин' : '',
      ),
      ('МАКС. ПУЛЬС', maxHr?.toString() ?? '—', maxHr != null ? 'уд/мин' : ''),
      ('КАДЕНС', cadence?.toString() ?? '—', cadence != null ? 'шаг/мин' : ''),
      (
        'НАБОР ВЫСОТЫ',
        elevation != null ? elevation.round().toString() : '—',
        elevation != null ? 'м' : '',
      ),
      if (pausesCount != null && pausesCount > 0)
        (
          'ПАУЗЫ',
          pausesCount.toString(),
          _fmtDur((pauses!['total_sec'] as num?) ?? 0),
        ),
    ];

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.7,
      children: tiles
          .map(
            (t) => Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.surface2,
                border: Border.all(color: c.border),
                borderRadius: BorderRadius.circular(AppRadius.rLg),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    t.$1,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: c.text3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: t.$2,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: c.text,
                          ),
                        ),
                        if (t.$3.isNotEmpty)
                          TextSpan(
                            text: ' ${t.$3}',
                            style: TextStyle(fontSize: 12, color: c.text3),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _narrativeCard(
    AppColors c,
    Map<String, dynamic> a,
    List<dynamic>? splits,
  ) {
    final nar = _buildNarrative(a, splits);
    final type = (a['activity_type'] as Map?)?['type'];
    final typeLabel = type == 'walk' ? 'Ходьба' : 'Бег';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(AppRadius.rLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.smart_toy_outlined, size: 16, color: c.brand),
              const SizedBox(width: 8),
              Text(
                nar.badge.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                  color: c.brand,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(
                  color: c.surface,
                  border: Border.all(color: c.border),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  typeLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: c.text2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _boldMarkupText(
            nar.text,
            base: TextStyle(fontSize: 14, height: 1.6, color: c.text2),
            bold: TextStyle(
              fontSize: 14,
              height: 1.6,
              color: c.text,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _intervalsTable(AppColors c, Map<String, dynamic> iv) {
    final reps = (iv['reps'] as List).cast<Map<String, dynamic>>();
    final hasHr = reps.any((r) => r['avg_hr'] != null);
    final recoveries =
        (iv['recoveries'] as List?)?.cast<Map<String, dynamic>>() ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.repeat, size: 16, color: c.text),
            const SizedBox(width: 8),
            Text(
              'Повторы',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: c.text,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _table(
          c,
          headers: hasHr ? ['#', 'Дист.', 'Темп', '♥'] : ['#', 'Дист.', 'Темп'],
          rows: [
            for (var i = 0; i < reps.length; i++)
              [
                '${i + 1}',
                '${(reps[i]['dist_m'] as num).round()} м',
                '${_fmtPace((reps[i]['pace_min_km'] as num).toDouble())}/км',
                if (hasHr) reps[i]['avg_hr']?.toString() ?? '—',
              ],
          ],
        ),
        if (recoveries.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.directions_walk, size: 13, color: c.text3),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Отдых между повторами: ~${_avgOf(recoveries.map((r) => r['dist_m'] as num?).toList()).round()} м, '
                  '${_fmtPace(_avgOf(recoveries.map((r) => r['pace_min_km'] as num?).toList()))}/км',
                  style: TextStyle(fontSize: 12, color: c.text3),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _splitsTable(AppColors c, List<dynamic> splits) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Icon(Icons.timer_outlined, size: 16, color: c.text),
          const SizedBox(width: 8),
          Text(
            'Сплиты по км',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: c.text,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _table(
        c,
        headers: const ['Км', 'Темп', 'Ср. пульс'],
        rows: [
          for (final s in splits.cast<Map<String, dynamic>>())
            [
              '${s['km']} км',
              '${_fmtPaceOrDash((s['pace'] as num?)?.toDouble())} /км',
              s['avg_hr']?.toString() ?? '—',
            ],
        ],
      ),
    ],
  );

  Widget _table(
    AppColors c, {
    required List<String> headers,
    required List<List<String>> rows,
  }) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(AppRadius.rMd),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        columnWidths: const {0: FlexColumnWidth(0.7)},
        children: [
          TableRow(
            decoration: BoxDecoration(color: c.surface2),
            children: headers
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
          for (final row in rows)
            TableRow(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              children: row
                  .map(
                    (cell) => Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Text(
                        cell,
                        style: TextStyle(fontSize: 13, color: c.text2),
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

// ── Форматирование ──────────────────────────────────────────────────────────

String _fmtDuration(num min) {
  final totalSec = (min * 60).round();
  final h = totalSec ~/ 3600, m = (totalSec % 3600) ~/ 60, s = totalSec % 60;
  return h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
      : '$m:${s.toString().padLeft(2, '0')}';
}

String _fmtDur(num sec) {
  final s = sec.round();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, ss = s % 60;
  return h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${ss.toString().padLeft(2, '0')}'
      : '$m:${ss.toString().padLeft(2, '0')}';
}

String _fmtPace(double paceMinPerKm) {
  int m = paceMinPerKm.floor();
  int s = ((paceMinPerKm - m) * 60).round();
  if (s == 60) {
    m++;
    s = 0;
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

String _fmtPaceOrDash(double? paceMinPerKm) =>
    paceMinPerKm == null ? '—' : _fmtPace(paceMinPerKm);

double _avgOf(List<num?> arr) {
  final v = arr
      .where((x) => x != null && x.isFinite)
      .map((x) => x!.toDouble())
      .toList();
  if (v.isEmpty) return 0;
  return v.reduce((a, b) => a + b) / v.length;
}

String _pluralRu(int n) {
  final m = n % 10, m100 = n % 100;
  if (m100 >= 11 && m100 <= 14) return 'ов';
  if (m == 1) return '';
  if (m >= 2 && m <= 4) return 'а';
  return 'ов';
}

/// Перенос renderChart()'а рисующей части — та же идея (грид-линии, залитая
/// область 12% непрозрачности, линия, полосы "быстрых" интервалов), только
/// координаты считаются под реальный размер CustomPaint, а не фиксированный
/// SVG viewBox 800x160.
class _LineChartPainter extends CustomPainter {
  final List<(double, double?)> valid;
  final double totalX, yMin, yMax;
  final Color color, gridColor;
  final bool invert;
  final List<(double, double)> bands;

  _LineChartPainter({
    required this.valid,
    required this.totalX,
    required this.yMin,
    required this.yMax,
    required this.color,
    required this.gridColor,
    this.invert = false,
    this.bands = const [],
  });

  double _yRange() => (yMax - yMin) > 0 ? (yMax - yMin) : 1.0;

  double _xPix(double x, double w) => totalX > 0 ? (x / totalX) * w : 0;

  double _yPix(double y, double h) {
    var t = (y - yMin) / _yRange();
    if (invert) t = 1 - t;
    return (1 - t) * h;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;

    // Грид (min/mid/max)
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final yv in [yMin, (yMin + yMax) / 2, yMax]) {
      final y = _yPix(yv, h);
      canvas.drawLine(Offset(0, y), Offset(w, y), gridPaint);
    }

    // Полосы "быстрых" интервалов
    final bandPaint = Paint()
      ..color = const Color(0xFFF85C1E).withValues(alpha: 0.14);
    for (final b in bands) {
      final x0 = _xPix(b.$1, w), x1 = _xPix(b.$2, w);
      canvas.drawRect(Rect.fromLTRB(x0, 0, max(x0 + 1, x1), h), bandPaint);
    }

    // Линия + залитая область
    final linePath = Path();
    final areaPath = Path();
    for (var i = 0; i < valid.length; i++) {
      final x = _xPix(valid[i].$1, w), y = _yPix(valid[i].$2!, h);
      if (i == 0) {
        linePath.moveTo(x, y);
        areaPath.moveTo(x, h);
        areaPath.lineTo(x, y);
      } else {
        linePath.lineTo(x, y);
        areaPath.lineTo(x, y);
      }
    }
    areaPath.lineTo(_xPix(valid.last.$1, w), h);
    areaPath.close();

    canvas.drawPath(areaPath, Paint()..color = color.withValues(alpha: 0.12));
    canvas.drawPath(
      linePath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) =>
      oldDelegate.valid != valid ||
      oldDelegate.color != color ||
      oldDelegate.invert != invert;
}

class _Narrative {
  final String badge;
  final String text; // содержит **bold** маркеры вместо HTML <strong>
  const _Narrative(this.badge, this.text);
}

/// Перенос buildNarrative() из analiz-gpx-fit/index.html — та же логика,
/// **bold** вместо <strong> (рендерится через _boldMarkupText ниже).
_Narrative _buildNarrative(Map<String, dynamic> a, List<dynamic>? splits) {
  final sentences = <String>[];
  String badge = 'Равномерная тренировка';
  final actType = (a['activity_type'] as Map?)?['type'];
  final actGen = actType == 'walk' ? 'прогулки' : 'пробежки';

  final iv = a['intervals'] as Map<String, dynamic>?;
  if (iv != null) {
    final kind = iv['kind'];
    badge = kind == 'intervals'
        ? 'Интервальная тренировка'
        : 'Фартлек / ускорения';
    final reps = (iv['reps'] as List).cast<Map<String, dynamic>>();
    final repDist = _avgOf(reps.map((r) => r['dist_m'] as num?).toList())
        .round();
    final repPace = _avgOf(reps.map((r) => r['pace_min_km'] as num?).toList());
    final recoveries =
        (iv['recoveries'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final recDist = recoveries.isNotEmpty
        ? _avgOf(recoveries.map((r) => r['dist_m'] as num?).toList()).round()
        : null;
    final recPace = recoveries.isNotEmpty
        ? _avgOf(recoveries.map((r) => r['pace_min_km'] as num?).toList())
        : null;

    var lead = kind == 'intervals'
        ? 'Похоже на интервальную тренировку: **${reps.length} повтор${_pluralRu(reps.length)} по ~$repDist м** в темпе **${_fmtPace(repPace)}/км**'
        : 'Похоже на фартлек: **${reps.length} ускорени${reps.length == 1 ? 'е' : 'й'}** разной длины (в среднем ~$repDist м) в темпе около **${_fmtPace(repPace)}/км**';
    if (recDist != null) {
      lead +=
          ', отдых между ними — ~$recDist м трусцой в темпе ${_fmtPace(recPace!)}/км';
    }
    lead += '.';
    sentences.add(lead);

    final warmup = iv['warmup'] as Map<String, dynamic>?;
    final cooldown = iv['cooldown'] as Map<String, dynamic>?;
    final wc = <String>[];
    if (warmup != null) {
      wc.add(
        'разминка ~${((warmup['dist_m'] as num) / 1000).toStringAsFixed(2)} км',
      );
    }
    if (cooldown != null) {
      wc.add(
        'заминка ~${((cooldown['dist_m'] as num) / 1000).toStringAsFixed(2)} км',
      );
    }
    if (wc.isNotEmpty) sentences.add('Плюс ${wc.join(' и ')}.');

    final extraReps =
        (iv['extra_reps'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    if (extraReps.isNotEmpty) {
      final exN = extraReps.length;
      final exDist = _avgOf(extraReps.map((r) => r['dist_m'] as num?).toList())
          .round();
      sentences.add(
        '${exN == 1 ? 'Ещё был один короткий всплеск' : 'Ещё было $exN коротких всплеска'} (~$exDist м) — в набор не считаем: '
        'заметно короче остальных повторов или не держит темп плато внутри себя (похоже на случайный скачок — светофор, GPS-шум и т.п.).',
      );
    }
  } else {
    final ns = a['negative_split'] as Map<String, dynamic>?;
    if (ns != null) {
      final diffPct = (ns['diff_pct'] as num).toDouble();
      if (diffPct < -1.5) {
        badge = 'Негативный сплит';
        sentences.add(
          'Вторая половина $actGen быстрее первой на **${diffPct.abs().toStringAsFixed(1)}%** — хороший контроль темпа.',
        );
      } else if (diffPct > 1.5) {
        badge = 'Позитивный сплит';
        sentences.add(
          'Вторая половина медленнее первой на **${diffPct.toStringAsFixed(1)}%** — обычно так и есть на длинных или тяжёлых тренировках.',
        );
      } else {
        sentences.add(
          'Темп по дистанции ровный — разница между половинами $actGen меньше 1.5%.',
        );
      }
    }
    final consistency = a['pace_consistency'] as num?;
    if (consistency != null) {
      final cd = consistency.toDouble();
      final stabLabel = cd < 0.03
          ? 'очень стабильный'
          : cd < 0.07
          ? 'стабильный'
          : 'неровный';
      sentences.add(
        'Темп по километрам — **$stabLabel** (разброс ${(cd * 100).toStringAsFixed(1)}%).',
      );
    }
  }

  final decoupling = a['hr_decoupling'] as num?;
  if (decoupling != null && decoupling > 5) {
    sentences.add(
      'Пульс «подъедает» темп к концу тренировки — эффективность (скорость на удар пульса) упала на **${decoupling.toStringAsFixed(1)}%** '
      'во второй половине. Это нормально для длинных/жарких тренировок, но может говорить и о недовосстановлении.',
    );
  }

  final validSplits = (splits ?? [])
      .cast<Map<String, dynamic>>()
      .where((s) => s['pace'] != null)
      .toList();
  if (validSplits.isNotEmpty) {
    final best = validSplits.reduce(
      (a, b) => (a['pace'] as num) <= (b['pace'] as num) ? a : b,
    );
    sentences.add(
      'Лучший километр — №${best['km']}, ${_fmtPace((best['pace'] as num).toDouble())}/км.',
    );
  }

  final pauses = a['pauses'] as Map<String, dynamic>?;
  final pausesCount = (pauses?['count'] as num?) ?? 0;
  if (pausesCount > 0) {
    sentences.add(
      'Остановок: $pausesCount (суммарно ${_fmtDur((pauses!['total_sec'] as num?) ?? 0)}).',
    );
  }

  return _Narrative(badge, sentences.join(' '));
}

/// Рендерит текст с **bold**-маркерами как RichText с жирными вставками.
Widget _boldMarkupText(
  String markup, {
  required TextStyle base,
  required TextStyle bold,
}) {
  final parts = markup.split('**');
  final spans = <TextSpan>[];
  for (var i = 0; i < parts.length; i++) {
    if (parts[i].isEmpty) continue;
    spans.add(TextSpan(text: parts[i], style: i.isOdd ? bold : base));
  }
  return Text.rich(TextSpan(children: spans));
}
