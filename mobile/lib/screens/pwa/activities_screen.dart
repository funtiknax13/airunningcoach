import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:share_plus/share_plus.dart';

import '../../state/coach_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';

class PwaActivitiesScreen extends StatelessWidget {
  const PwaActivitiesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.watch<CoachStore>();
    return PageBody(
      refresh: store.loadActivities,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 10,
          children: [
            Text(
              tr(context, 'nav.activities'),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => importActivity(context),
                  icon: const Icon(Icons.upload_file, size: 17),
                  label: const Text('GPX / FIT'),
                ),
                FilledButton.icon(
                  onPressed: () => editActivity(context),
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('Добавить'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: () => importUrl(context),
          icon: const Icon(Icons.link, size: 16),
          label: const Text('Импорт по ссылке'),
        ),
        LoadNotice('activities', retry: store.loadActivities),
        PwaCard(
          child: store.activities.isEmpty
              ? EmptyMessage(tr(context, 'activities.empty'))
              : Column(
                  children: [
                    for (var i = 0; i < store.activities.length; i++) ...[
                      ActivityRow(
                        store.activities[i],
                        onTap: () => openPage(
                          context,
                          ActivityDetailScreen(
                            id: number(store.activities[i]['id']).toInt(),
                          ),
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (action) async {
                            if (action == 'edit') {
                              editActivity(
                                context,
                                activity: store.activities[i],
                              );
                              return;
                            }
                            if (await confirmAction(
                                  context,
                                  'Удалить тренировку?',
                                ) &&
                                context.mounted) {
                              await perform(context, () async {
                                await store.api.delete(
                                  '/activities/${store.activities[i]['id']}',
                                );
                                await store.loadActivities();
                                await store.loadWorkouts();
                              });
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text('Редактировать'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Удалить'),
                            ),
                          ],
                        ),
                      ),
                      if (i < store.activities.length - 1)
                        const Divider(height: 1),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

Future<void> importActivity(BuildContext context) async {
  final store = context.read<CoachStore>();
  await perform(context, () async {
    final file = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['gpx', 'fit'],
    );
    if (file.isEmpty) return;
    if (await file.single.length() > 15 * 1024 * 1024) {
      throw StateError('Файл слишком большой (максимум 15 МБ)');
    }
    final bytes = await file.single.readAsBytes();
    final result = object(
      await store.api.upload('/activities/import', file.single.name, bytes),
    );
    await store.loadActivities();
    await store.loadWorkouts();
    await store.badges();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result['ai_analysis_pending'] == true
                ? 'Тренировка загружена. Разбор тренера появится в чате.'
                : 'Тренировка загружена',
          ),
        ),
      );
    }
  });
}

Future<void> importUrl(BuildContext context) async {
  final controller = TextEditingController();
  final store = context.read<CoachStore>();
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, change) => AlertDialog(
        title: const Text('Импорт по ссылке'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://…/activity.gpx'),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(dialog),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    change(() => busy = true);
                    await perform(dialog, () async {
                      await store.api.post('/activities/import-url', {
                        'url': controller.text.trim(),
                      });
                      await store.loadActivities();
                      await store.loadWorkouts();
                      if (dialog.mounted) Navigator.pop(dialog);
                    });
                    if (dialog.mounted) change(() => busy = false);
                  },
            child: Text(busy ? 'Загрузка…' : 'Импортировать'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
}

Future<void> editActivity(BuildContext context, {Json? activity}) async {
  final store = context.read<CoachStore>();
  final fields = <String, TextEditingController>{};
  for (final k in [
    'distance_km',
    'duration_min',
    'avg_heart_rate',
    'max_heart_rate',
    'elevation_gain',
    'notes',
  ]) {
    fields[k] = TextEditingController(
      text: k == 'duration_min'
          ? durationInput(activity?[k])
          : activity?[k]?.toString() ?? '',
    );
  }
  var date = dateOf(activity?['date']) ?? DateTime.now();
  var type = activity?['activity_type']?.toString() ?? 'run';
  String? effort = activity?['effort']?.toString();
  var busy = false;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => StatefulBuilder(
      builder: (sheet, change) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(sheet).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                activity == null
                    ? 'Новая тренировка'
                    : 'Редактировать тренировку',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Вид активности'),
                items: const [
                  DropdownMenuItem(value: 'run', child: Text('Бег')),
                  DropdownMenuItem(value: 'ride', child: Text('Велосипед')),
                  DropdownMenuItem(value: 'walk', child: Text('Ходьба')),
                  DropdownMenuItem(value: 'hike', child: Text('Поход')),
                  DropdownMenuItem(value: 'swim', child: Text('Плавание')),
                  DropdownMenuItem(value: 'strength', child: Text('Силовая')),
                  DropdownMenuItem(value: 'workout', child: Text('Тренировка')),
                  DropdownMenuItem(value: 'other', child: Text('Другое')),
                ],
                onChanged: (v) => change(() => type = v!),
              ),
              TextButton.icon(
                onPressed: () async {
                  final selected = await showDatePicker(
                    context: sheet,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (selected == null || !sheet.mounted) return;
                  final time = await showTimePicker(
                    context: sheet,
                    initialTime: TimeOfDay.fromDateTime(date),
                  );
                  if (sheet.mounted) {
                    change(
                      () => date = DateTime(
                        selected.year,
                        selected.month,
                        selected.day,
                        time?.hour ?? date.hour,
                        time?.minute ?? date.minute,
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.calendar_today, size: 16),
                label: Text(
                  fmtDate(context, date.toIso8601String(), 'd MMM yyyy, HH:mm'),
                ),
              ),
              for (final e in const {
                'distance_km': 'Дистанция, км',
                'duration_min': 'Время, мин:сек или ч:мин:сек',
                'avg_heart_rate': 'Средний пульс',
                'max_heart_rate': 'Максимальный пульс',
                'elevation_gain': 'Набор высоты, м',
                'notes': 'Заметки',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextField(
                    controller: fields[e.key],
                    keyboardType: e.key == 'notes'
                        ? TextInputType.multiline
                        : e.key == 'duration_min'
                        ? TextInputType.datetime
                        : const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: e.value),
                  ),
                ),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Легко'),
                    selected: effort == 'easy',
                    onSelected: (v) => change(() => effort = v ? 'easy' : null),
                  ),
                  ChoiceChip(
                    label: const Text('Тяжело'),
                    selected: effort == 'hard',
                    onSelected: (v) => change(() => effort = v ? 'hard' : null),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        change(() => busy = true);
                        await perform(sheet, () async {
                          final payload = <String, dynamic>{
                            'date': date.toUtc().toIso8601String(),
                            'activity_type': type,
                            'effort': effort,
                          };
                          for (final e in fields.entries) {
                            if (e.key == 'notes') {
                              payload[e.key] = e.value.text.trim();
                              continue;
                            }
                            if (e.key == 'duration_min') {
                              payload[e.key] = parseDuration(e.value.text);
                              if (payload[e.key] == null) {
                                throw const FormatException(
                                  'Проверьте время тренировки',
                                );
                              }
                              continue;
                            }
                            final text = e.value.text.trim().replaceAll(
                              ',',
                              '.',
                            );
                            if (text.isNotEmpty && num.tryParse(text) == null) {
                              throw FormatException('Проверьте поле: ${e.key}');
                            }
                            payload[e.key] = text.isEmpty
                                ? null
                                : e.key.contains('heart_rate')
                                ? num.parse(text).toInt()
                                : num.parse(text);
                          }
                          if (number(payload['distance_km']) <= 0 ||
                              number(payload['duration_min']) <= 0) {
                            throw const FormatException(
                              'Укажите дистанцию и время больше нуля',
                            );
                          }
                          if (activity == null) {
                            await store.api.post('/activities', payload);
                          } else {
                            await store.api.put(
                              '/activities/${activity['id']}',
                              payload,
                            );
                          }
                          await store.loadActivities();
                          await store.loadWorkouts();
                          await store.badges();
                          if (sheet.mounted) Navigator.pop(sheet);
                        });
                        if (sheet.mounted) change(() => busy = false);
                      },
                child: Text(busy ? 'Сохраняем…' : 'Сохранить'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  for (final field in fields.values) {
    field.dispose();
  }
}

class ActivityDetailScreen extends StatefulWidget {
  const ActivityDetailScreen({super.key, required this.id});
  final int id;
  @override
  State<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends State<ActivityDetailScreen> {
  Json? activity;
  String? error;
  String series = 'hr';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final api = context.read<CoachStore>().api;
      final responses = await Future.wait([
        api.get('/activities/${widget.id}'),
        api.get('/activities/${widget.id}/detail'),
      ]);
      final result = {...object(responses[0]), ...object(responses[1])};
      if (mounted) {
        setState(() {
          activity = result;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = activity;
    if (data == null) {
      return StandalonePage(
        title: 'Анализ тренировки',
        body: Center(
          child: error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error!),
                    TextButton(onPressed: load, child: const Text('Повторить')),
                  ],
                ),
        ),
      );
    }
    final c = colorsOf(context);
    final track = objects(data['track_points']);
    final coords = track
        .where((p) => p['lat'] != null && p['lon'] != null)
        .map((p) => LatLng(number(p['lat']), number(p['lon'])))
        .toList();
    final analysis = object(data['analysis']);
    final graph = <Offset>[];
    for (var i = 0; i < track.length; i++) {
      final p = track[i];
      double? value = p[series] == null ? null : number(p[series]);
      if (series == 'pace') {
        value = null;
        if (i > 0) {
          final seconds = number(p['t']) - number(track[i - 1]['t']);
          final km = number(p['dist']) - number(track[i - 1]['dist']);
          if (km > 0 && seconds > 0) value = seconds / 60 / km;
        }
      }
      if (value != null && value.isFinite) {
        graph.add(Offset(number(p['dist']), value));
      }
    }
    return StandalonePage(
      title: 'Анализ тренировки',
      actions: [
        IconButton(
          icon: const Icon(Icons.share_outlined),
          onPressed: () => SharePlus.instance.share(
            ShareParams(
              text:
                  '${fmtDate(context, data['date'])}: ${data['distance_km']} км, ${duration(data['duration_min'])}, ${pace(data['pace_min_per_km'])}/км',
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          onPressed: () async {
            await editActivity(context, activity: data);
            if (mounted) load();
          },
        ),
      ],
      body: PageBody(
        refresh: load,
        children: [
          Text(
            fmtDate(context, data['date'], 'd MMMM yyyy, HH:mm'),
            style: TextStyle(color: c.text2),
          ),
          const SizedBox(height: 12),
          MetricGrid([
            ('Дистанция', number(data['distance_km']).toStringAsFixed(2), 'км'),
            ('Средний темп', pace(data['pace_min_per_km']), '/км'),
            ('Время', duration(data['duration_min']), ''),
            (
              data['max_heart_rate'] == null
                  ? 'Средний пульс'
                  : 'Пульс · макс ${data['max_heart_rate']}',
              data['avg_heart_rate']?.toString() ?? '—',
              'уд/мин',
            ),
            if (data['elevation_gain'] != null)
              (
                'Набор высоты',
                number(data['elevation_gain']).round().toString(),
                'м',
              ),
            if (data['avg_cadence'] != null)
              ('Каденс', data['avg_cadence'].toString(), 'шаг/мин'),
          ]),
          const SizedBox(height: 16),
          if (coords.length >= 2)
            PwaCard(
              title: 'Маршрут',
              icon: Icons.route,
              child: SizedBox(
                height: 240,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: FlutterMap(
                    options: MapOptions(
                      initialCameraFit: CameraFit.bounds(
                        bounds: LatLngBounds.fromPoints(coords),
                        padding: const EdgeInsets.all(24),
                      ),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'pro.airunningcoach.mobile',
                      ),
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: coords,
                            strokeWidth: 4,
                            color: c.brand,
                          ),
                        ],
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: coords.first,
                            width: 18,
                            height: 18,
                            child: Icon(Icons.circle, size: 16, color: c.green),
                          ),
                          Marker(
                            point: coords.last,
                            width: 18,
                            height: 18,
                            child: Icon(Icons.flag, size: 18, color: c.brand),
                          ),
                        ],
                      ),
                      const SimpleAttributionWidget(
                        source: Text('© OpenStreetMap'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (track.isNotEmpty)
            PwaCard(
              title: 'Графики',
              icon: Icons.show_chart,
              child: Column(
                children: [
                  Wrap(
                    spacing: 5,
                    children: [
                      for (final e in const {
                        'hr': 'Пульс',
                        'pace': 'Темп',
                        'ele': 'Высота',
                        'cad': 'Каденс',
                      }.entries)
                        ChoiceChip(
                          label: Text(e.value),
                          selected: series == e.key,
                          onSelected: (_) => setState(() => series = e.key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (graph.length > 1)
                    SizedBox(
                      height: 160,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _LinePainter(
                          graph,
                          series == 'hr' ? c.red : c.brand,
                        ),
                      ),
                    )
                  else
                    const EmptyMessage(
                      'Нет данных для этого графика',
                      icon: Icons.show_chart,
                    ),
                  Text(
                    'Дистанция, км · ${series == 'hr'
                        ? 'уд/мин'
                        : series == 'pace'
                        ? 'мин/км'
                        : series == 'ele'
                        ? 'м'
                        : 'шаг/мин'}',
                    style: TextStyle(fontSize: 10, color: c.text3),
                  ),
                ],
              ),
            ),
          if (analysis.isNotEmpty)
            PwaCard(
              title: 'Разбор тренировки',
              icon: Icons.analytics_outlined,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (analysis['pace_consistency'] != null)
                    Text(
                      'Вариативность темпа: ${number(analysis['pace_consistency']).toStringAsFixed(1)}%',
                    ),
                  if (analysis['hr_decoupling'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Изменение отношения темпа к пульсу: ${number(analysis['hr_decoupling']).toStringAsFixed(1)}%',
                      ),
                    ),
                  if (object(analysis['pauses']).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Остановок: ${object(analysis['pauses'])['count']}',
                      ),
                    ),
                  if (analysis['intervals'] != null)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('Обнаружена интервальная структура'),
                    ),
                ],
              ),
            ),
          if (objects(data['splits']).isNotEmpty)
            _splitTable(
              context,
              'Сплиты по километрам',
              objects(data['splits']),
              false,
            ),
          if (objects(data['laps']).isNotEmpty)
            _splitTable(context, 'Круги', objects(data['laps']), true),
          if (data['notes']?.toString().isNotEmpty == true)
            PwaCard(title: 'Заметки', child: Text(data['notes'].toString())),
        ],
      ),
    );
  }

  Widget _splitTable(
    BuildContext context,
    String title,
    List<Json> rows,
    bool laps,
  ) => PwaCard(
    title: title,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 22,
        columns: [
          DataColumn(label: Text(laps ? '№' : 'Км')),
          if (laps) const DataColumn(label: Text('Дистанция')),
          const DataColumn(label: Text('Темп')),
          const DataColumn(label: Text('Пульс')),
        ],
        rows: rows
            .map(
              (r) => DataRow(
                cells: [
                  DataCell(Text((r[laps ? 'num' : 'km'] ?? '—').toString())),
                  if (laps)
                    DataCell(Text('${r['dist_km']?.toString() ?? '—'} км')),
                  DataCell(Text(pace(r['pace']))),
                  DataCell(Text(r['avg_hr']?.toString() ?? '—')),
                ],
              ),
            )
            .toList(),
      ),
    ),
  );
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.values, this.color);
  final List<Offset> values;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final minX = values.map((p) => p.dx).reduce(math.min),
        maxX = values.map((p) => p.dx).reduce(math.max);
    final minY = values.map((p) => p.dy).reduce(math.min),
        maxY = values.map((p) => p.dy).reduce(math.max);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x =
          (values[i].dx - minX) / math.max(.001, maxX - minX) * size.width;
      final y =
          size.height -
          12 -
          (values[i].dy - minY) /
              math.max(.001, maxY - minY) *
              (size.height - 24);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) =>
      old.values != values || old.color != color;
}
