class ActivityItem {
  final int id;
  final DateTime date;
  final double distanceKm;
  final double durationMin;
  final double paceMinPerKm;
  final int? avgHeartRate;
  final String activityType;
  final String? notes;

  ActivityItem({
    required this.id,
    required this.date,
    required this.distanceKm,
    required this.durationMin,
    required this.paceMinPerKm,
    this.avgHeartRate,
    required this.activityType,
    this.notes,
  });

  factory ActivityItem.fromJson(Map<String, dynamic> json) => ActivityItem(
    id: json['id'] as int,
    date: DateTime.parse(json['date'] as String),
    distanceKm: (json['distance_km'] as num).toDouble(),
    durationMin: (json['duration_min'] as num).toDouble(),
    paceMinPerKm: (json['pace_min_per_km'] as num).toDouble(),
    avgHeartRate: json['avg_heart_rate'] as int?,
    activityType: json['activity_type'] as String? ?? 'run',
    notes: json['notes'] as String?,
  );

  /// "6:00" вместо "5:60" — см. ту же логику на фронте (utils/activityNarrative.ts).
  String get paceLabel {
    final m = paceMinPerKm.floor();
    var s = ((paceMinPerKm - m) * 60).round();
    var mm = m;
    if (s == 60) {
      s = 0;
      mm += 1;
    }
    return '$mm:${s.toString().padLeft(2, '0')}';
  }
}
