import 'api_client.dart';
import '../models/chat_message.dart';

class ChatApi {
  ChatApi(this._client);
  final ApiClient _client;

  Future<List<ChatMessageItem>> history() async {
    final res = await _client.get('/chat/history?limit=50');
    return (res as List)
        .map((e) => ChatMessageItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ChatMessageItem> send(String message) async {
    final res = await _client.post('/chat/message', {
      'message': message,
      'context_type': 'general',
      'lang': 'ru',
    });
    return ChatMessageItem.fromJson(res as Map<String, dynamic>);
  }
}
