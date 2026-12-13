import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' hide Path;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/tool_ui.dart';

/// Генератор маршрутов — перенос
/// frontend-v2/public/tools/generator-marshrutov/index.html. Маршрутизация
/// (ORS через серверный ключ) и подгонка длины кольца/крюка целиком на
/// бэкенде (/api/tools/route) — здесь только карта, точки, параметры и
/// рендер готового трека. Перетаскивание маркеров (drag) из веб-версии не
/// перенесено — точки переставляются повторным тапом по карте в режиме
/// "На карте", то же самое действие, только без drag поверх него.
class RouteGeneratorScreen extends StatefulWidget {
  final VoidCallback onToggleTheme;
  const RouteGeneratorScreen({super.key, required this.onToggleTheme});

  @override
  State<RouteGeneratorScreen> createState() => _RouteGeneratorScreenState();
}

const _speedKmh = {'run': 11.0, 'walk': 5.5, 'bike': 22.0};
const _kmChips = [5.0, 10.0, 21.0, 42.0, 100.0];

class _RouteGeneratorScreenState extends State<RouteGeneratorScreen> {
  final _mapController = MapController();
  final _kmCtrl = TextEditingController(text: '10');

  String _mode = 'run';
  String _terrain = 'city';
  bool _noSteps = false;
  LatLng? _start;
  LatLng? _finish;
  double _km = 10;
  int _seed = 1;
  String _arm = 'start';

  bool _generating = false;
  bool _locating = false;
  String? _error;
  List<List<double>>? _routeCoords; // [lng, lat, ele?]
  double _distM = 0;
  double? _ascent;
  bool _loop = true;

  @override
  void dispose() {
    _kmCtrl.dispose();
    super.dispose();
  }

  void _setKm(double v) {
    if (!v.isFinite) return;
    v = (v * 2).round() / 2;
    v = v.clamp(1, 100);
    setState(() {
      _km = v;
      _kmCtrl.text = v == v.roundToDouble()
          ? v.toStringAsFixed(0)
          : v.toStringAsFixed(1);
    });
  }

  void _setPoint(String which, LatLng p) {
    setState(() {
      if (which == 'start') {
        _start = p;
      } else {
        _finish = p;
      }
    });
  }

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _toast('Геолокация недоступна', err: true);
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        _toast('Включите геолокацию в настройках', err: true);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      final p = LatLng(pos.latitude, pos.longitude);
      _setPoint('start', p);
      _mapController.move(p, 14);
    } catch (_) {
      _toast('Не удалось определить местоположение', err: true);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _toast(String msg, {bool err = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: err ? Colors.red.shade700 : null,
        duration: Duration(seconds: err ? 4 : 2),
      ),
    );
  }

  Future<void> _generate({bool newSeed = true}) async {
    if (_start == null) {
      _toast('Сначала задайте точку старта', err: true);
      return;
    }
    if (newSeed) _seed = Random().nextInt(100000);
    final loop = _finish == null;
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final body = jsonEncode({
        'mode': _mode,
        'terrain': _terrain,
        'no_steps': _noSteps,
        'km': _km,
        'seed': _seed,
        'start': {'lat': _start!.latitude, 'lng': _start!.longitude},
        if (_finish != null)
          'finish': {'lat': _finish!.latitude, 'lng': _finish!.longitude},
      });
      final resp = await http
          .post(
            Uri.parse('https://airunningcoach.pro/api/tools/route'),
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 45));
      final data = resp.body.isNotEmpty ? jsonDecode(resp.body) : {};
      if (resp.statusCode != 200) {
        final detail = data is Map ? data['detail'] : null;
        throw Exception(
          detail is String ? detail : 'Не удалось построить маршрут',
        );
      }
      final rawCoords = (data as Map)['coords'] as List?;
      if (rawCoords == null || rawCoords.isEmpty) {
        throw Exception(
          'Маршрут не найден — попробуйте другую точку или дистанцию',
        );
      }
      final coords = rawCoords
          .map((c) => (c as List).map((v) => (v as num).toDouble()).toList())
          .toList();
      setState(() {
        _routeCoords = coords;
        _distM = (data['distance_m'] as num?)?.toDouble() ?? 0;
        _ascent = (data['ascent'] as num?)?.toDouble();
        _loop = loop;
      });
      final latLngs = coords.map((c) => LatLng(c[1], c[0])).toList();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          _mapController.fitCamera(
            CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(latLngs),
              padding: const EdgeInsets.all(40),
            ),
          );
        } catch (_) {}
      });
      _toast('Маршрут готов: ${(_distM / 1000).toStringAsFixed(1)} км');
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() => _error = msg);
      _toast(msg, err: true);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  Future<void> _downloadGpx() async {
    final coords = _routeCoords;
    if (coords == null) return;
    final typeLabel = {'run': 'бег', 'walk': 'ходьба', 'bike': 'вело'}[_mode];
    final name = 'Маршрут $typeLabel ${(_distM / 1000).toStringAsFixed(1)}км';
    final pts = coords.map((c) {
      final lng = c[0], lat = c[1];
      final ele = c.length > 2 ? c[2] : null;
      return '<trkpt lat="$lat" lon="$lng">${ele != null ? '<ele>$ele</ele>' : ''}</trkpt>';
    }).join();
    final gpx =
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<gpx version="1.1" creator="AIRunningCoach Route Generator" xmlns="http://www.topografix.com/GPX/1/1">\n'
        '<metadata><name>${_esc(name)}</name></metadata>\n<trk><name>${_esc(name)}</name><trkseg>$pts</trkseg></trk>\n</gpx>';
    final dir = await getTemporaryDirectory();
    final safeName = name.replaceAll(RegExp(r'\s+'), '_');
    final file = File('${dir.path}/$safeName.gpx');
    await file.writeAsString(gpx);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: name),
    );
  }

  String _fmtTime(double min) {
    final h = min ~/ 60;
    final m = (min % 60).round();
    return h > 0 ? '$h ч $m мин' : '$m мин';
  }

  String _fmtPace(double minPerKm) {
    if (!minPerKm.isFinite) return '—';
    int m = minPerKm.floor();
    int s = ((minPerKm - m) * 60).round();
    if (s == 60) {
      s = 0;
      m++;
    }
    return '$m:${s.toString().padLeft(2, '0')}/км';
  }

  static const _faqData = [
    (
      'Как генератор попадает в нужную дистанцию?',
      'Для кольца — итеративно подбирает длину петли по факту построенного маршрута. Для старт+финиш — вставляет доп. точку-крюк нужного размера и тоже уточняет по факту: реальные дороги всегда длиннее прямой линии, поэтому один запрос редко попадает точно с первого раза.',
    ),
    (
      'Можно ли задать и старт, и финиш, а не только кольцо?',
      'Да. Без финиша строится кольцо от старта заданной длины. С финишем — маршрут из точки в точку, тоже подогнанный под заданную дистанцию, если по прямой между точками короче.',
    ),
    (
      'Чем «Город» отличается от «Тропы и парки»?',
      'Это разные профили маршрутизации: «Город» держится улиц и тротуаров, «Тропы и парки» — предпочитает грунтовые дорожки, парки и природные зоны там, где они есть поблизости.',
    ),
    (
      'Можно ли скачать построенный маршрут на часы?',
      'Да, кнопка «Поделиться GPX» отдаёт файл в стандартном формате GPX — его понимают часы Garmin, Coros, Suunto и большинство спортивных приложений.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = colorsOf(context);

    return Scaffold(
      backgroundColor: c.bg,
      appBar: toolAppBar(context, c, widget.onToggleTheme),
      body: Column(
        children: [
          SizedBox(height: 260, child: _mapArea(c)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
              children: [
                _modeSection(c),
                const SizedBox(height: 20),
                _pointsSection(c),
                const SizedBox(height: 20),
                _distanceSection(c),
                const SizedBox(height: 20),
                _terrainSection(c),
                const SizedBox(height: 20),
                _actionsSection(c),
                if (_routeCoords != null) ...[
                  const SizedBox(height: 20),
                  _resultCard(c),
                ],
                const SizedBox(height: 24),
                toolCtaBlock(
                  c,
                  title: 'Тренируйтесь по плану, а не просто по маршруту',
                  body: 'AI-тренер составит программу под ваши цели и историю пробежек.',
                  buttonText: 'Построить план бесплатно →',
                  utmCampaign: 'generator-marshrutov',
                ),
                const SizedBox(height: 24),
                ...toolFaqItems(context, c, _faqData),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mapArea(AppColors c) {
    final markers = <Marker>[
      if (_start != null)
        Marker(point: _start!, width: 30, height: 30, child: _pin(c.brand)),
      if (_finish != null)
        Marker(point: _finish!, width: 30, height: 30, child: _pin(c.text)),
    ];
    final route = _routeCoords
        ?.map((coord) => LatLng(coord[1], coord[0]))
        .toList();

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: const LatLng(55.751244, 37.618423),
            initialZoom: 12,
            onTap: (tapPos, point) => _setPoint(_arm, point),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.airunningcoach.airunningcoach_mobile',
            ),
            if (route != null && route.length >= 2) ...[
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: route,
                    color: c.brand.withValues(alpha: 0.22),
                    strokeWidth: 11,
                  ),
                ],
              ),
              PolylineLayer(
                polylines: [
                  Polyline(points: route, color: c.brand, strokeWidth: 5),
                ],
              ),
            ],
            MarkerLayer(markers: markers),
          ],
        ),
        if (_generating)
          Container(
            color: Colors.black.withValues(alpha: 0.28),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(AppRadius.rLg),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: c.brand,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Строим маршрут…',
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _pin(Color color) => Transform.translate(
    offset: const Offset(0, -13),
    child: Transform.rotate(
      angle: -pi / 4,
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: color,
          border: Border.all(color: Colors.white, width: 3),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(11),
            topRight: Radius.circular(11),
            bottomLeft: Radius.circular(11),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _sectionLabel(AppColors c, IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Icon(icon, size: 13, color: c.text3),
        const SizedBox(width: 7),
        Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            color: c.text3,
          ),
        ),
      ],
    ),
  );

  Widget _seg(
    AppColors c,
    List<(String, IconData, String)> options,
    String value,
    void Function(String) onChanged,
  ) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: c.surface3,
      borderRadius: BorderRadius.circular(AppRadius.rMd),
    ),
    child: Row(
      children: options
          .map(
            (o) => Expanded(
              child: GestureDetector(
                onTap: () => onChanged(o.$1),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: value == o.$1 ? c.surface : null,
                    borderRadius: BorderRadius.circular(AppRadius.r),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        o.$2,
                        size: 17,
                        color: value == o.$1 ? c.brand : c.text2,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        o.$3,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: value == o.$1 ? c.brand : c.text2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
          .toList(),
    ),
  );

  Widget _modeSection(AppColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _sectionLabel(c, Icons.directions_run, 'Тип активности'),
      _seg(
        c,
        [
          ('run', Icons.directions_run, 'Бег'),
          ('walk', Icons.directions_walk, 'Ходьба'),
          ('bike', Icons.directions_bike, 'Велосипед'),
        ],
        _mode,
        (v) => setState(() => _mode = v),
      ),
    ],
  );

  Widget _pointRow(AppColors c, {required bool isStart}) {
    final point = isStart ? _start : _finish;
    final armed = _arm == (isStart ? 'start' : 'finish');
    final name = point == null
        ? (isStart ? 'Старт не задан' : 'Финиш (необязательно)')
        : (isStart ? 'Старт' : 'Финиш');
    final coord = point == null
        ? (isStart
              ? 'нажмите «На карте» или «моё место»'
              : 'без финиша — построим петлю')
        : '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(AppRadius.r),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: isStart ? c.brand : c.text,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.text,
                  ),
                ),
                Text(
                  coord,
                  style: TextStyle(fontSize: 11, color: c.text3),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          _miniBtn(
            c,
            'На карте',
            armed,
            () => setState(() => _arm = isStart ? 'start' : 'finish'),
          ),
          const SizedBox(width: 6),
          if (isStart)
            _iconMiniBtn(
              c,
              _locating ? Icons.hourglass_empty : Icons.my_location,
              _useMyLocation,
            )
          else
            _iconMiniBtn(c, Icons.close, () => setState(() => _finish = null)),
        ],
      ),
    );
  }

  Widget _miniBtn(AppColors c, String label, bool armed, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: armed ? c.brand : c.surface,
            border: Border.all(color: armed ? c.brand : c.border2),
            borderRadius: BorderRadius.circular(AppRadius.r),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: armed ? Colors.white : c.text2,
            ),
          ),
        ),
      );

  Widget _iconMiniBtn(AppColors c, IconData icon, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: c.surface,
            border: Border.all(color: c.border2),
            borderRadius: BorderRadius.circular(AppRadius.r),
          ),
          child: Icon(icon, size: 14, color: c.text2),
        ),
      );

  Widget _pointsSection(AppColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _sectionLabel(c, Icons.location_on_outlined, 'Точки'),
      _pointRow(c, isStart: true),
      _pointRow(c, isStart: false),
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          _finish == null
              ? 'Без финиша строится кольцо заданной длины от старта. С финишем — маршрут из точки в точку.'
              : 'Финиш задан — маршрут старт → финиш подгоняется под заданную дистанцию доп. петлёй/крюком, если по прямой короче.',
          style: TextStyle(fontSize: 11, color: c.text3, height: 1.4),
        ),
      ),
    ],
  );

  Widget _distanceSection(AppColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _sectionLabel(c, Icons.straighten, 'Дистанция'),
      Row(
        children: [
          _stepBtn(c, Icons.remove, () => _setKm(_km - 0.5)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextField(
                controller: _kmCtrl,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: c.text,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  suffixText: ' км',
                ),
                onChanged: (v) {
                  final d = double.tryParse(v.replaceAll(',', '.'));
                  if (d != null) _km = d.clamp(1, 100);
                },
                onSubmitted: (v) =>
                    _setKm(double.tryParse(v.replaceAll(',', '.')) ?? _km),
                onTapOutside: (_) {
                  FocusScope.of(context).unfocus();
                  _setKm(
                    double.tryParse(_kmCtrl.text.replaceAll(',', '.')) ?? _km,
                  );
                },
              ),
            ),
          ),
          _stepBtn(c, Icons.add, () => _setKm(_km + 0.5)),
        ],
      ),
      Text(
        _finish == null ? 'длина кольца' : 'желаемая длина',
        style: TextStyle(fontSize: 11, color: c.text3),
      ),
      const SizedBox(height: 8),
      SliderTheme(
        data: SliderThemeData(
          activeTrackColor: c.brand,
          inactiveTrackColor: c.surface3,
          thumbColor: c.brand,
          overlayShape: SliderComponentShape.noOverlay,
        ),
        child: Slider(value: _km, min: 1, max: 100, onChanged: _setKm),
      ),
      Wrap(
        spacing: 8,
        children: _kmChips
            .map(
              (v) => GestureDetector(
                onTap: () => _setKm(v),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: _km == v ? c.brandLight : c.surface,
                    border: Border.all(color: _km == v ? c.brand : c.border2),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    v.toStringAsFixed(0),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _km == v ? c.brand : c.text2,
                    ),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    ],
  );

  Widget _stepBtn(AppColors c, IconData icon, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: c.surface2,
            border: Border.all(color: c.border2),
            borderRadius: BorderRadius.circular(AppRadius.r),
          ),
          child: Icon(icon, size: 15, color: c.text2),
        ),
      );

  Widget _terrainSection(AppColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _sectionLabel(c, Icons.tune, 'Предпочтения'),
      _seg(
        c,
        [
          ('city', Icons.location_city, 'Город'),
          ('nature', Icons.park_outlined, 'Тропы и парки'),
        ],
        _terrain,
        (v) => setState(() => _terrain = v),
      ),
      const SizedBox(height: 10),
      GestureDetector(
        onTap: () => setState(() => _noSteps = !_noSteps),
        child: Row(
          children: [
            Checkbox(
              value: _noSteps,
              activeColor: c.brand,
              onChanged: (v) => setState(() => _noSteps = v ?? false),
            ),
            Text(
              'Без лестниц',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: c.text2,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _actionsSection(AppColors c) => Column(
    children: [
      toolCalcButton(
        c,
        _generating ? 'Строим маршрут…' : 'Построить маршрут',
        _generating ? () {} : () => _generate(),
      ),
      if (_error != null) ...[
        const SizedBox(height: 10),
        Text(_error!, style: TextStyle(color: c.red, fontSize: 13)),
      ],
      if (_routeCoords != null) ...[
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _generating ? null : () => _generate(),
            icon: Icon(Icons.shuffle, size: 16, color: c.text2),
            label: Text('Другой вариант', style: TextStyle(color: c.text2)),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: c.border),
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.rMd),
              ),
            ),
          ),
        ),
      ],
    ],
  );

  Widget _resultCard(AppColors c) {
    final dist = _distM / 1000;
    final mins = (dist / _speedKmh[_mode]!) * 60;
    final paceOrSpeed = _mode == 'bike'
        ? '${(dist / (mins / 60)).toStringAsFixed(1)} км/ч'
        : _fmtPace(mins / dist);

    return Container(
      padding: const EdgeInsets.all(18),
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
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: dist.toStringAsFixed(2),
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: c.text,
                      ),
                    ),
                    TextSpan(
                      text: ' км',
                      style: TextStyle(fontSize: 15, color: c.text3),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: c.brandLight,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  _loop ? 'кольцо' : 'старт → финиш',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: c.brand,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _statChip(c, Icons.schedule, _fmtTime(mins)),
              _statChip(
                c,
                Icons.trending_up,
                '${_ascent != null ? _ascent!.round() : '—'} м',
              ),
              _statChip(c, Icons.speed, paceOrSpeed),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _downloadGpx,
              icon: const Icon(Icons.ios_share, size: 16, color: Colors.white),
              label: const Text('Поделиться GPX'),
              style: ElevatedButton.styleFrom(
                backgroundColor: c.brand,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.rMd),
                ),
                elevation: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statChip(AppColors c, IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(
      color: c.surface2,
      borderRadius: BorderRadius.circular(AppRadius.r),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: c.brand),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: c.text2,
          ),
        ),
      ],
    ),
  );
}
