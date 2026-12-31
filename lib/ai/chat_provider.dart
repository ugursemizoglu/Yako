/// Sohbetteki tek bir adım.
sealed class ChatMessage {
  const ChatMessage();
}

class UserSaid extends ChatMessage {
  const UserSaid(this.text);
  final String text;
}

class YakoSaid extends ChatMessage {
  const YakoSaid(this.text);
  final String text;
}

/// Yapay zekanın istediği işler ve sonuçları; geçmişte birlikte durur.
class TasksDone extends ChatMessage {
  const TasksDone(this.reply, this.results);

  final ChatReply reply;

  /// [ChatReply.calls] ile aynı sırada.
  final List<String> results;
}

/// Yapay zekanın telefonda yapılmasını istediği iş.
class ToolCall {
  const ToolCall(this.name, this.args, {this.id});

  final String name;
  final Map<String, dynamic> args;
  final String? id;
}

class ChatReply {
  const ChatReply(this.text, {this.calls = const [], this.raw});

  final String text;
  final List<ToolCall> calls;

  /// Sağlayıcının kendi biçimindeki cevap; geçmişte aynen geri gönderilir.
  final Object? raw;
}

/// Yapay zekaya tanıtılan bir iş. [parameters] bir JSON Schema'dır.
class ToolSpec {
  const ToolSpec(this.name, this.description, this.parameters);

  final String name;
  final String description;
  final Map<String, dynamic> parameters;
}

/// Yapay zeka sağlayıcısı. Gemini dışındakiler (DeepSeek, Ollama) de bunu uygular.
abstract interface class ChatProvider {
  /// [messages] eskiden yeniye sıralıdır ve kullanıcının sözüyle biter.
  /// Sorun olursa [ChatException] fırlatır.
  Future<ChatReply> reply({
    required String system,
    required List<ChatMessage> messages,
    List<ToolSpec> tools = const [],
  });
}

/// Kullanıcıya olduğu gibi gösterilebilecek Türkçe bir hata.
class ChatException implements Exception {
  const ChatException(this.message);

  final String message;

  @override
  String toString() => message;
}
