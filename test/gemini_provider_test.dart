import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yako/ai/chat_provider.dart';
import 'package:yako/ai/gemini_provider.dart';

void main() {
  Future<ChatReply> ask(MockClientHandler handler) =>
      GeminiProvider(
        apiKey: 'test-key',
        client: MockClient(handler),
        timeout: const Duration(milliseconds: 20),
        retryDelay: Duration.zero,
      ).reply(
        system: 'Sen Yako',
        messages: const [
          UserSaid('selam'),
          YakoSaid('merhaba'),
          UserSaid('nasılsın'),
        ],
      );

  http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  Matcher failsWith(String text) => throwsA(
    isA<ChatException>().having((e) => e.message, 'message', contains(text)),
  );

  test('sohbeti gönderir, cevabı okur, anahtarı adrese yazmaz', () async {
    late http.Request sent;
    final answer = await ask((request) async {
      sent = request;
      return json({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': 'gizli düşünce', 'thought': true},
                {'text': 'İyiyim, '},
                {'text': 'şapkam da yerinde.'},
              ],
            },
          },
        ],
      });
    });

    expect(answer.text, 'İyiyim, şapkam da yerinde.');
    expect(sent.url.path, endsWith('/gemini-3.5-flash-lite:generateContent'));
    expect(sent.url.toString(), isNot(contains('test-key')));
    expect(sent.headers['x-goog-api-key'], 'test-key');
    final body = jsonDecode(sent.body) as Map<String, dynamic>;
    expect((body['contents'] as List).map((c) => c['role']), [
      'user',
      'model',
      'user',
    ]);
  });

  test('günlük sınır anlaşılır anlatılır', () {
    expect(
      ask(
        (_) async => json({
          'error': {
            'code': 429,
            'details': [
              {
                'violations': [
                  {'quotaId': 'GenerateRequestsPerDayPerProjectPerModel'},
                ],
              },
            ],
          },
        }, 429),
      ),
      failsWith('Bugünkü ücretsiz konuşma hakkımız doldu'),
    );
  });

  test('dakikalık sınır günlük sınırdan ayrılır', () {
    expect(
      ask(
        (_) async => json({
          'error': {'code': 429},
        }, 429),
      ),
      failsWith('Bir dakika bekleyip'),
    );
  });

  test('yanlış anahtar', () {
    expect(
      ask(
        (_) async => json({
          'error': {
            'details': [
              {'reason': 'API_KEY_INVALID'},
            ],
          },
        }, 400),
      ),
      failsWith('anahtarın kabul edilmedi'),
    );
  });

  test('internet yok', () {
    expect(
      ask((_) async => throw http.ClientException('x')),
      failsWith('İnternete ulaşamadım'),
    );
  });

  for (final (name, fail) in [
    ('5xx', () async => http.Response('', 503)),
    ('zaman aşımı', () => Completer<http.Response>().future),
  ]) {
    test('$name bir kez yeniden denenir', () async {
      var tries = 0;
      final answer = await ask((_) async {
        if (++tries == 1) return fail();
        return json({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'geldim'},
                ],
              },
            },
          ],
        });
      });
      expect(answer.text, 'geldim');

      tries = 0;
      await expectLater(
        ask((_) {
          tries++;
          return fail();
        }),
        throwsA(isA<ChatException>()),
      );
      expect(tries, 2);
    });
  }

  test('sınır dolunca yeniden denenmez', () async {
    var tries = 0;
    await expectLater(
      ask((_) async {
        tries++;
        return http.Response('', 429);
      }),
      throwsA(isA<ChatException>()),
    );
    expect(tries, 1);
  });

  test('JSON olmayan sunucu hatası', () {
    expect(
      ask((_) async => http.Response('<html>', 503)),
      failsWith('çok yoğun'),
    );
  });

  test('engellenen cevap 112 yolunu gösterir', () {
    expect(
      ask(
        (_) async => json({
          'promptFeedback': {'blockReason': 'SAFETY'},
        }),
      ),
      failsWith('112'),
    );
  });

  test('iş çağrısı okunur, imzası bozulmadan geri gider', () async {
    final parts = [
      {
        'functionCall': {
          'id': 'c1',
          'name': 'ara',
          'args': {'kisi': 'Anne'},
        },
        'thoughtSignature': 'imza',
      },
    ];
    final sent = <Map<String, dynamic>>[];
    final gemini = GeminiProvider(
      apiKey: 'k',
      client: MockClient((request) async {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return json({
          'candidates': [
            {
              'content': {'parts': parts},
            },
          ],
        });
      }),
    );
    const tools = [
      ToolSpec('ara', 'Arar', {'type': 'object'}),
    ];
    final reply = await gemini.reply(
      system: 's',
      messages: const [UserSaid('annemi ara')],
      tools: tools,
    );
    expect(reply.calls.single.args, {'kisi': 'Anne'});
    expect(sent.first['tools'][0]['functionDeclarations'][0]['name'], 'ara');

    await gemini.reply(
      system: 's',
      messages: [
        const UserSaid('annemi ara'),
        TasksDone(reply, const ['arandı']),
        const YakoSaid('Aradım.'),
        const UserSaid('sağ ol'),
      ],
    );
    final contents = sent.last['contents'] as List;
    expect(contents[1], {'role': 'model', 'parts': parts});
    expect(contents[2]['parts'][0]['functionResponse'], {
      'id': 'c1',
      'name': 'ara',
      'response': {'sonuc': 'arandı'},
    });
    expect(sent.last.containsKey('tools'), isFalse);
  });
}
