import 'package:flutter/foundation.dart';

import '../api/api_client.dart';

typedef Json = Map<String, dynamic>;
Json object(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Json> objects(dynamic value) =>
    value is List ? value.map(object).toList() : [];
double number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
DateTime? dateOf(dynamic value) =>
    DateTime.tryParse(value?.toString() ?? '')?.toLocal();
String dayKey(DateTime date) => date.toIso8601String().substring(0, 10);
DateTime monday(DateTime date) {
  final d = DateTime(date.year, date.month, date.day);
  return d.subtract(Duration(days: d.weekday - 1));
}

class CoachStore extends ChangeNotifier {
  CoachStore(this.api);
  final ApiClient api;
  List<Json> activities = [], workouts = [], goals = [], messages = [];
  Json stats = {}, insights = {}, limits = {}, achievements = {};
  int unread = 0, unseen = 0, supportUnread = 0;
  bool sending = false, generating = false;
  final Set<String> loading = {};
  final Map<String, String> errors = {};
  final Set<String> loaded = {};
  bool _disposed = false;
  void changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _load(String key, Future<void> Function() task) async {
    if (loading.contains(key)) return;
    loading.add(key);
    errors.remove(key);
    changed();
    try {
      await task();
      loaded.add(key);
    } catch (e) {
      errors[key] = e.toString();
    } finally {
      loading.remove(key);
      changed();
    }
  }

  Future<void> loadActivities() => _load('activities', () async {
    activities = objects(await api.get('/activities'));
  });
  Future<void> loadWorkouts() => _load('workouts', () async {
    workouts = objects(await api.get('/training/workouts'));
  });
  Future<void> loadGoals() => _load('goals', () async {
    goals = objects(await api.get('/goals'));
  });
  Future<void> loadMessages() => _load('chat', () async {
    messages = objects(await api.get('/chat/history?limit=100'));
    if (_disposed) return;
    await api.post('/chat/mark-read');
    unread = 0;
  });
  Future<void> loadLimits() => _load('limits', () async {
    limits = object(await api.get('/auth/me/limits'));
  });
  Future<void> loadAchievements() => _load('achievements', () async {
    achievements = object(await api.get('/achievements'));
    if (_disposed) return;
    await api.post('/achievements/mark-seen');
    unseen = 0;
  });
  Future<void> loadDashboard() async {
    await Future.wait([
      loadActivities(),
      loadWorkouts(),
      loadGoals(),
      _load('stats', () async {
        stats = object(await api.get('/activities/stats'));
      }),
      _load('insights', () async {
        insights = object(await api.get('/ai-insights/dashboard'));
      }),
    ]);
  }

  Future<void> badges() async {
    try {
      final values = await Future.wait([
        api.get('/chat/unread-count'),
        api.get('/achievements/unseen-count'),
        api.get('/support/tickets/unread-count'),
      ]);
      unread = number(object(values[0])['count']).toInt();
      unseen = number(object(values[1])['count']).toInt();
      supportUnread = number(object(values[2])['count']).toInt();
      changed();
    } catch (_) {
      /* A transient badge failure must not block navigation. */
    }
  }

  Future<void> send(String text, String lang) async {
    if (sending || text.trim().isEmpty) return;
    sending = true;
    errors.remove('send');
    final pending = <String, dynamic>{
      'id': -DateTime.now().microsecondsSinceEpoch,
      'role': 'user',
      'content': text,
      'created_at': DateTime.now().toIso8601String(),
      'pending': true,
    };
    messages.add(pending);
    changed();
    try {
      final reply = object(
        await api.post('/chat/message', {
          'message': text,
          'lang': lang,
          'context_type': 'general',
        }),
      );
      // Retire only same-week proposals that the server superseded.
      if (reply['plan_draft'] != null) {
        for (final message in messages) {
          if (message['context_type'] == 'plan_proposal' &&
              object(message['plan_draft'])['start'] ==
                  object(reply['plan_draft'])['start']) {
            message['context_type'] = 'plan_proposal_superseded';
          }
        }
      }
      pending.remove('pending');
      if (number(reply['id']) == 0) {
        pending['failed'] = true;
      }
      messages.add(reply);
    } catch (e) {
      pending.remove('pending');
      pending['failed'] = true;
      errors['send'] = e.toString();
      rethrow;
    } finally {
      sending = false;
      changed();
      loadLimits();
    }
  }

  Future<void> confirm(Json message) async {
    final reply = object(
      await api.post('/chat/plans/confirm', {'message_id': message['id']}),
    );
    message['context_type'] = 'plan_proposal_confirmed';
    messages.add(reply);
    changed();
    await loadWorkouts();
  }

  Future<void> generate(int weeks, bool today) async {
    if (generating) return;
    generating = true;
    changed();
    try {
      final result = object(
        await api.post(
          '/training/plans/generate?weeks=$weeks&include_today=$today',
        ),
      );
      if (result['status'] != 'running') {
        await loadWorkouts();
        generating = false;
      }
    } catch (_) {
      generating = false;
      rethrow;
    } finally {
      changed();
      loadLimits();
    }
  }

  Future<void> pollPlan() async {
    if (!generating) return;
    final status = object(await api.get('/training/plans/status'))['status'];
    if (status == 'failed') {
      generating = false;
      errors['workouts'] = 'Не удалось подготовить план';
      changed();
    }
    if (status == 'done' || status == 'idle') {
      generating = false;
      await loadWorkouts();
    }
  }

  Future<void> restorePlanStatus() async {
    try {
      generating =
          object(await api.get('/training/plans/status'))['status'] ==
          'running';
      changed();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
