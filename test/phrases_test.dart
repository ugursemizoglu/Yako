import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Step;
import 'package:yako/ai/chat_provider.dart';
import 'package:yako/lesson/lesson.dart';
import 'package:yako/lesson/lesson_store.dart';
import 'package:yako/lesson/method.dart';
import 'package:yako/lesson/producer.dart';
import 'package:yako/library/language.dart';
import 'package:yako/library/library.dart';
import 'package:yako/library/library_screen.dart';
import 'package:yako/library/phrases.dart';
import 'package:yako/lists/lists.dart';
import 'package:yako/notes/notes.dart';
import 'package:yako/tasks/phone.dart';
import 'package:yako/tasks/task_planner.dart';

import 'fake_folder.dart';
import 'fake_phone.dart';
import 'fake_store.dart';
import 'fake_voice.dart';

class Writer implements ChatProvider {
  final asked = <String>[];
  Object answer = '';

  @override
  Future<ChatReply> reply({
    required String system,
    required List<ChatMessage> messages,
    List<ToolSpec> tools = const [],
  }) async {
    expect(tools, isEmpty);
    asked.add((messages.single as UserSaid).text);
    if (answer case final ChatException e) throw e;
    return ChatReply(answer as String);
  }
}

void main() {
  const en = Language.english;
  final sample = File('ornek-kutuphane/ogrenme/ingilizce/materyal/ornek.srt')
      .readAsBytesSync();

  group('kalıp çıkarma', () {
    Phrases prose(String text, [Language language = en]) =>
        extractPhrases('x', text, language, subtitle: false);

    test('sık geçen kalıp öne gelir, parçası ve adlar elenir', () {
      final found = prose(
        'I am looking forward to the trip to the big city by the sea today. '
        'She is looking forward to dinner with Michael and his family again. '
        'We were looking forward to a quiet evening with Michael at home.',
      );
      expect(found.chunks.first, 'looking forward to');
      expect(found.chunks, isNot(contains('looking forward')));
      expect(
        [...found.chunks, ...found.words].join(' '),
        isNot(contains('michael')),
      );
      for (final c in found.chunks) {
        expect(c, isNot(matches(r'( the| a| and)$')));
      }
    });

    test('örnek altyazı gibi kısa dosyadan da kalıp çıkar', () {
      final found = extractPhrases(
        'ornek.srt',
        utf8.decode(sample),
        en,
        subtitle: true,
      );
      expect(found.chunks.length, inInclusiveRange(6, 40));
      expect(found.words, contains('baker'));
    });

    test('Türkçe karşılıklı listenin yalnızca yabancı yanı alınır', () {
      final found = prose(
        'Kelimelerim\n1. look for - aramak\n2) get rid of: kurtulmak\n'
        '• as soon as possible = en kısa sürede\nwindow\tpencere\n',
      );
      expect(found.chunks, ['look for', 'get rid of', 'as soon as possible']);
      expect(
        prose('give up vazgeçmek\nlook after bakmak\nset off yürümek').chunks,
        ['give up', 'look after', 'set off'],
      );
      expect(found.words, contains('window'));
      expect(found.words, isNot(contains('pencere')));
      final ru = prose(
        'доброе утро - günaydın\nещё раз - bir daha\nокно - pencere\n',
        Language.russian,
      );
      expect(ru.chunks, ['доброе утро', 'еще раз']);
      expect(ru.words, ['окно']);
    });

    test('karşılıklı listede örnek cümle ve açıklama alınmaz', () {
      final found = prose(
        'En sık kalıplar: 90 tane\n\n'
        'Bu dosya (...) yerine kelime koy. Altında 1 örnek var.\n\n'
        "1. I'm (just) about to ... = üzereyim\n\nI'm about to leave the house.\n\n"
        '2. Do you mind if ... = sence sorun olur mu; izin verir misin\n\n'
        'Do you mind if I sit here?\n\n'
        '3. No way! = yok artık\n\nReally? No way!\n\n'
        '4. as ... as = kadar\n\n5. borrow = ödünç almak\n',
      );
      expect(found.chunks, ["I'm about to", 'do you mind if', 'no way']);
      expect(found.words, ['borrow']);
    });

    test('Almancada yazım korunur', () {
      const de = Language.german;
      final found = prose(
        'Ich gehe heute nach Hause. Gehst du jetzt nach Hause? '
        'Die Straße ist groß. Wir sehen die Straße ist groß genug.',
        de,
      );
      expect(found.chunks, contains('nach Hause'));
      expect(found.chunks.join(' '), contains('Straße ist groß'));
      expect(
        prose(
          'nach Hause - eve\nkeine Ahnung - bilmem\nBrot - ekmek',
          de,
        ).chunks,
        ['nach Hause', 'keine Ahnung'],
      );
      expect(
        parseMade('nach hause | Ich gehe nach Hause. | Eve gidiyorum.', de, [
          'nach Hause',
        ], {}).single.chunk,
        'nach Hause',
      );
    });

    test('kalıplar dosyalardan sırayla, az çalışılan önce seçilir', () {
      expect(
        pickMixed(
          [
            ['a', 'b', 'c'],
            ['x', 'y'],
          ],
          4,
          used: {'a': 2},
        ),
        ['b', 'x', 'c', 'y'],
      );
    });
  });

  test('yöntem yazısından adımlar sırasıyla çıkar', () {
    for (final (text, steps) in [
      ('Önce metni dinle. Sonra GÖLGELEME yap.', [Step.listen, Step.shadow]),
      ('Dinle-anlat yöntemi', [Step.retell]),
      (
        '1. Chunk listesi çıkar\n2. Shadowing\n3. Kendi cümlelerinle anlat',
        [Step.chunk, Step.shadow, Step.retell],
      ),
      ('Annemi ara ve mesaj gönder.', <Step>[]),
    ]) {
      expect(readMethod(text), steps, reason: text);
    }
  });

  test('cevabın yalnızca düzgün satırları alınır', () {
    final made = parseMade(
      '''
Here are your sentences:
1. look for | I often look for my keys. | Anahtarlarımı sık sık ararım.
look for | I often look for my keys! | Aynısı.
look for | We found it. | Kalıp yok.
give up | Never **give up**, as i'm told. | Erken vazgeçme.
made up | It is a made up story. | Listede yok.
look for | Мы look for дом. | Karışık.
look for | I look for work every day. | Biliniyor.
look for | eksik satır
''',
      en,
      ['look for', 'give up'],
      {sentenceKey('I look for work every day')},
    );
    expect(made.map((m) => m.text), [
      'I often look for my keys.',
      "Never give up, as I'm told.",
    ]);
    expect(made.first.meaning, 'Anahtarlarımı sık sık ararım.');
  });

  group('ders', () {
    late FakeVoice voice;
    late FakeFolder folder;
    late LessonStore store;
    late Lessons lessons;
    late Writer writer;
    final now = DateTime(2027, 1, 1, 20);

    setUp(() {
      voice = FakeVoice();
      writer = Writer();
      folder = FakeFolder()
        ..files['ingilizce/materyal/ornek.srt'] = sample
        ..files['ingilizce/materyal/liste.pdf'] = utf8.encode(
          'look for - aramak\ngive up - vazgeçmek\nget rid of - kurtulmak\n',
        );
      store = LessonStore(FakeStore());
      lessons = Lessons(
        voice: voice,
        planner: TaskPlanner(
          FakePhone(),
          notes: Notes(FakeStore()),
          lists: Lists(FakeStore()),
          memory: Notes.memory(FakeStore()),
          now: () => now,
        ),
        store: store,
        library: Library(folder, FakeStore()),
        producer: Producer(() async => writer),
      );
      writer.answer = [
        for (final (i, w) in [
          'keys', 'work', 'help', 'food', 'money', 'friends', 'answers', //
          'books', 'shoes', 'water', 'a taxi', 'my bag',
        ].indexed)
          'look for | We look for $w tonight. | Anlam $i',
      ].join('\n');
    });

    test('Gemini yalnızca kalıpları ve kelimeleri görür', () async {
      await store.learn(en, 'though', 'Secret line though.', now);
      expect(await lessons.produce(en), 12);
      final sent = writer.asked.single;
      expect(sent, contains('look for'));
      expect(sent, contains('though'));
      expect(sent, isNot(contains('Secret')));
      expect(sent, isNot(contains('aramak')));
      for (final s in await lessons.library.sentences(en, 'ornek.srt')) {
        expect(sent, isNot(contains(s.text)));
      }
      final chunks = sent.split('\n\n').first.split('\n').skip(1);
      expect(chunks.length, lessThanOrEqualTo(Producer.mostChunks));
      expect(chunks.every((c) => c.split(' ').length <= 6), isTrue);
    });

    test('hazır cümle varken yeniden istek gitmez, çalışılan gelmez', () async {
      await store.setSteps(en, const [Step.shadow]);
      var lesson = await lessons.openMade(en);
      expect(lesson.lines, hasLength(10));
      expect(lesson.lines.first.meaning, 'Anlam 0');
      await lesson.start(LessonMode.listen);
      expect(lesson.practised, 10);
      expect((await store.made(en)).where((m) => !m.used), hasLength(2));
      // İnternet yoksa kalan iki cümleyle sürer.
      writer.answer = const ChatException('internet yok');
      lesson = await lessons.openMade(en);
      expect(lesson.lines, hasLength(2));
      expect(writer.asked, hasLength(2));
      await lesson.start(LessonMode.listen);
      await expectLater(
        lessons.openMade(en),
        throwsA(
          isA<TaskException>().having((e) => e.message, 'm', 'internet yok'),
        ),
      );
    });

    test('kalıp yoksa veya anahtar yoksa anlaşılır söyler', () async {
      folder.files.clear();
      await expectLater(lessons.produce(en), throwsA(isA<TaskException>()));
      expect(writer.asked, isEmpty);
    });

    test('adımlar sırayla dizilir, cümle bir kez sayılır', () async {
      await store.setSteps(en, const [Step.listen, Step.chunk, Step.shadow]);
      final lesson = await lessons.openMade(en);
      expect(lesson.lines.map((l) => l.step).toList(), [
        ...List.filled(6, Step.listen),
        Step.chunk,
        ...List.filled(6, Step.shadow),
      ]);
      expect(lesson.lines.where((l) => !l.extra), hasLength(6));
      expect(lesson.lines[6].text, 'look for');
    });

    test('dinle-anlat: kullanılan kelimeler söylenir', () async {
      await store.setSteps(en, const [Step.retell]);
      final lesson = await lessons.openMade(en);
      final at = lesson.lines.indexWhere((l) => l.step == Step.retell);
      expect(at, 6);
      lesson.index = at;
      voice.script.addAll([
        'we look for keys and work',
        'and we need help tonight',
        silence,
      ]);
      lesson.start(LessonMode.shadow);
      await pumpEventQueue(times: 300);
      expect(lesson.index, at + 1);
      expect(
        voice.spoken,
        containsAllInOrder([
          'We look for keys tonight.',
          'We look for help tonight.',
          'Güzel anlattın.',
        ]),
      );
      await lesson.pause();
    });

    test('dinle-anlat sırasında dersi bitir ve 112 çalışır', () async {
      await store.setSteps(en, const [Step.retell]);
      final lesson = await lessons.openMade(en);
      lesson.index = 6;
      voice.script.addAll(['dare see beat here', silence, 'dersi bitir']);
      lesson.start(LessonMode.shadow);
      await pumpEventQueue(times: 300);
      expect(lesson.phase, LessonPhase.done);
    });

    testWidgets('yöntem ilk derste onaylatılır, kalıplar ve seviye görünür', (
      tester,
    ) async {
      folder.files['ingilizce/yontem/yontem.txt'] = utf8.encode(
        'Önce dinle, sonra gölgeleme yap.',
      );
      tester.view
        ..physicalSize = const Size(360, 2200)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        MaterialApp(home: LibraryScreen(lessons: lessons)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('3 kalıp ve kelime'), findsOneWidget);
      await tester.tap(find.text('B1'));
      await tester.pumpAndSettle();
      expect(await store.level(en), Level.b1);
      await tester.tap(find.text('ornek.srt'));
      await tester.pumpAndSettle();
      expect(find.text('Böyle çalışalım mı?'), findsOneWidget);
      await tester.tap(find.text('Onayla'));
      await tester.pumpAndSettle();
      expect(await store.steps(en), [Step.listen, Step.shadow]);
      expect(find.text('Tekrarla'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Ders akışın: Dinle → Gölgele'), findsOneWidget);
      await tester.tap(find.text('Yeni cümlelerle çalış'));
      await tester.pumpAndSettle();
      expect(find.text('Anlam 0'), findsOneWidget);
    });
  });
}
