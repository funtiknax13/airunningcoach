import 'api_client.dart';
import '../models/activity.dart';

class ActivitiesApi {
  ActivitiesApi(this._client);
  final ApiClient _client;

  Future<List<ActivityItem>> list() async {
    final res = await _client.get('/activities?limit=100');
    return (res as List)
        .map((e) => ActivityItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
