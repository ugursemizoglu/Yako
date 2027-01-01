import 'package:yako/ai/chat_provider.dart';

class FakeProvider implements ChatProvider {
  Future<String> Function() answer = () async => 'merhaba';
  final calls = <List<ToolCall>>[];
  final asked = <List<ChatMessage>>[];
  final systems = <String>[];

  @override
  Future<ChatReply> reply({
    required String system,
    required List<ChatMessage> messages,
    List<ToolSpec> tools = const [],
  }) async {
    asked.add(messages);
    systems.add(system);
    if (calls.isNotEmpty) return ChatReply('', calls: calls.removeAt(0));
    return ChatReply(await answer());
  }
}
