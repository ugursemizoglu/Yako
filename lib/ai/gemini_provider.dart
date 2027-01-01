import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'chat_provider.dart';

class GeminiProvider implements ChatProvider {
  GeminiProvider({
    required this._apiKey,
    this.model = 'gemini-3.5-flash-lite',
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    this.retryDelay = const Duration(seconds: 1),
    this.maxTokens = 2048,
  }) : _client = client ?? http.Client();

  final String _apiKey;
  final String model;

  /// Tek bir denemenin süresi; gecikirse bir kez daha denenir.
  final Duration timeout;
  final Duration retryDelay;
  final int maxTokens;
  final http.Client _client;

  @override
  Future<ChatReply> reply({
    required String system,
    required List<ChatMessage> messages,
    List<ToolSpec> tools = const [],
  }) async {
    Future<http.Response> send() => _client
        .post(
          Uri.https(
            'generativelanguage.googleapis.com',
            '/v1beta/models/$model:generateContent',
          ),
          // Anahtar adrese değil başlığa yazılır; adresler hata metnine sızabilir.
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': _apiKey,
          },
          body: jsonEncode({
            'systemInstruction': {
              'parts': [
                {'text': system},
              ],
            },
            'contents': [for (final m in messages) ..._contents(m)],
            if (tools.isNotEmpty)
              'tools': [
                {
                  'functionDeclarations': [
                    for (final t in tools)
                      {
                        'name': t.name,
                        'description': t.description,
                        'parameters': t.parameters,
                      },
                  ],
                },
              ],
            // Uzun bir anlatı ayrılırken tek cevapta çok işlev çağrılır.
            'generationConfig': {'maxOutputTokens': maxTokens},
          }),
        )
        .timeout(timeout);

    http.Response response;
    try {
      try {
        response = await send();
        if (response.statusCode >= 500) {
          await Future<void>.delayed(retryDelay);
          response = await send();
        }
      } on TimeoutException {
        response = await send();
      }
    } on TimeoutException {
      throw const ChatException('Cevap çok gecikti. Bir daha dener misin?');
    } on Exception {
      throw const ChatException(
        'İnternete ulaşamadım. Bağlantını kontrol eder misin?',
      );
    }

    final body = _decode(response.bodyBytes);
    if (response.statusCode != 200) throw _errorFor(response.statusCode, body);
    return _replyFrom(body);
  }

  static Map<String, dynamic> _decode(List<int> bytes) {
    try {
      final json = jsonDecode(utf8.decode(bytes));
      return json is Map<String, dynamic> ? json : const {};
    } on FormatException {
      return const {};
    }
  }

  ChatException _errorFor(int status, Map<String, dynamic> body) {
    final detail = jsonEncode(body['error'] ?? '');
    if (status == 401 ||
        status == 403 ||
        (status == 400 && detail.contains('API_KEY_INVALID'))) {
      return const ChatException(
        'Gemini anahtarın kabul edilmedi. Ayarlardan kontrol eder misin?',
      );
    }
    if (status == 429) {
      // Günlük sınır Pasifik saatiyle gece yarısı, Türkiye'de 10-11 gibi sıfırlanır.
      return detail.contains('PerDay')
          ? const ChatException(
              'Bugünkü ücretsiz konuşma hakkımız doldu. '
              'Sabah 11 gibi yenilenir, o zaman devam edelim.',
            )
          : const ChatException(
              'Ücretsiz kullanım sınırına takıldık. Bir dakika bekleyip tekrar '
              'dene. Yine olmazsa günlük hakkımız dolmuştur, sabah 11 gibi '
              'yenilenir.',
            );
    }
    if (status == 404) {
      return ChatException('Gemini "$model" modelini bulamadı.');
    }
    if (status >= 500) {
      return const ChatException(
        'Gemini şu an çok yoğun. Birazdan tekrar deneyelim.',
      );
    }
    return ChatException('Gemini isteği kabul etmedi (kod $status).');
  }

  static List<Map<String, dynamic>> _contents(ChatMessage message) {
    Map<String, dynamic> say(String role, String text) => {
      'role': role,
      'parts': [
        {'text': text},
      ],
    };
    return switch (message) {
      UserSaid(:final text) => [say('user', text)],
      YakoSaid(:final text) => [say('model', text)],
      TasksDone(:final reply, :final results) => [
        // İmzalı parçalar değişmeden dönmezse Gemini isteği reddeder.
        {'role': 'model', 'parts': reply.raw},
        {
          'role': 'user',
          'parts': [
            for (final (i, call) in reply.calls.indexed)
              {
                'functionResponse': {
                  'id': ?call.id,
                  'name': call.name,
                  'response': {'sonuc': results[i]},
                },
              },
          ],
        },
      ],
    };
  }

  static ChatReply _replyFrom(Map<String, dynamic> body) {
    final candidates = body['candidates'];
    if (candidates is List && candidates.isNotEmpty) {
      final candidate = candidates.first as Map<String, dynamic>;
      final content = candidate['content'];
      final parts = content is Map<String, dynamic> ? content['parts'] : null;
      if (parts is List) {
        final text = [
          for (final part in parts.cast<Map<String, dynamic>>())
            if (part['thought'] != true) part['text'] as String? ?? '',
        ].join().trim();
        final calls = [
          for (final part in parts.cast<Map<String, dynamic>>())
            if (part['functionCall'] case final Map<String, dynamic> call)
              ToolCall(
                call['name'] as String,
                call['args'] as Map<String, dynamic>? ?? const {},
                id: call['id'] as String?,
              ),
        ];
        if (text.isNotEmpty || calls.isNotEmpty) {
          return ChatReply(text, calls: calls, raw: parts);
        }
      }
    }
    // Cevap güvenlik süzgecine takılmış olabilir; konu ciddi olabileceği için
    // mesaj şaka yapmaz ve yardım yolunu gösterir.
    throw const ChatException(
      'Buna cevap veremedim. Kendini kötü hissediyorsan ya da tehlikedeysen '
      '112\'yi ara ve güvendiğin birine haber ver.',
    );
  }
}
