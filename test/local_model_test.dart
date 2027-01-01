import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yako/ai/chat_provider.dart';
import 'package:yako/ai/local_model.dart';
import 'package:yako/ai/model_section.dart';

import 'fake_model.dart';
import 'fake_provider.dart';

void main() {
  late FakeModel model;
  late FakeProvider gemini;

  setUp(() {
    model = FakeModel();
    gemini = FakeProvider();
  });

  LocalProvider make({ChatProvider? backup}) => LocalProvider(
    model,
    backup,
    firstLimit: const Duration(milliseconds: 20),
    limit: const Duration(milliseconds: 20),
  );

  Future<String> ask(LocalProvider p) async => (await p.reply(
    system: 's',
    messages: const [UserSaid('a'), YakoSaid('b'), UserSaid('c')],
  )).text;

  test('telefondaki model cevaplar, Gemini\'ye hiçbir şey gitmez', () async {
    expect(await ask(make(backup: gemini)), '[talk] yerel');
    expect(model.asked.single, ['a', 'b', 'c']);
    expect(model.done, ['warm']);
    expect(gemini.asked, isEmpty);
  });

  test('yavaş kalırsa dersin kalanı Gemini ile sürer', () async {
    model.answer = () => Completer<String>().future;
    final provider = make(backup: gemini);
    expect(await ask(provider), 'merhaba');
    expect(model.done, ['warm', 'cancel', 'close']);
    expect(await ask(provider), 'merhaba');
    expect(model.asked, hasLength(1));
  });

  test('hatada ve boş cevapta da Gemini\'ye geçer', () async {
    model.answer = () async => throw const ChatException('x');
    expect(await ask(make(backup: gemini)), 'merhaba');
    model.answer = () async => ' ';
    expect(await ask(make(backup: gemini)), 'merhaba');
  });

  test('anahtar yoksa hata anlaşılır, sonra yeniden denenir', () async {
    model.answer = () => Completer<String>().future;
    final provider = make();
    await expectLater(ask(provider), throwsA(isA<ChatException>()));
    model.answer = () async => 'oldu';
    expect(await ask(provider), 'oldu');
  });

  testWidgets('ayarlarda iner, kapatılır, sorarak silinir', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ModelSection(model: model)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Modeli indir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(model.now.use, isFalse);
    await tester.tap(find.text('Modeli sil'));
    await tester.pumpAndSettle();
    expect(model.now.state, ModelState.ready);
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
    expect(model.now.state, ModelState.none);
  });
}
