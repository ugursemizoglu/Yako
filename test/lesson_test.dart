import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yako/lesson/compare.dart';
import 'package:yako/lesson/lesson.dart';
import 'package:yako/lesson/lesson_screen.dart';
import 'package:yako/lesson/lesson_store.dart';
import 'package:yako/lesson/teaser.dart';
import 'package:yako/library/language.dart';
import 'package:yako/library/library.dart';
import 'package:yako/library/text.dart';
import 'package:yako/lists/lists.dart';
import 'package:yako/notes/notes.dart';
import 'package:yako/tasks/task_planner.dart';

import 'fake_folder.dart';
import 'fake_phone.dart';
import 'fake_store.dart';
import 'fake_voice.dart';

/// Takılma şansı hep tutar.
class Always implements Random {
  @override
  double nextDouble() => 0;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => true;
}

void main() {
  const en = Language.english;
  final sample = File('ornek-kutuphane/ogrenme/ingilizce/materyal/ornek.srt')
      .readAsBytesSync();

  test('örnek altyazı cümlelere ayrılır', () {
    final found = parseSrt(decodeText(sample, latin1252));
    expect(found, hasLength(10));
    expect(
      found[3].text,
      'One day, the boat was not there and the water was very quiet.',
    );
    expect(found[3].from, 10000);
    expect(found[3].to, inInclusiveRange(13800, 14100));
  });

  group('karşılaştırma', () {
    List<String> bad(String text, String heard, [Language language = en]) =>
        compare(text, heard, language).where((s) => s != WordState.right);

    test('noktalama, kısaltma ve rakam yanlış sayılmaz', () {
      for (final (text, heard, language) in [
        ("Don't worry, it's OK!", 'do not worry it is okay', en),
        (
          'I’m gonna take 3 well-known boats.',
          "I am going to take three well known boats",
          en,
        ),
        ('Ещё раз!', 'еще раз', Language.russian),
        (
          'Die Straße hat 2 Häuser.',
          'die strasse hat zwei häuser',
          Language.german,
        ),
      ]) {
        expect(bad(text, heard, language), isEmpty, reason: text);
      }
    });

    test('yanlış ve eksik kelime ayrılır, fazlası sorun olmaz', () {
      final c = compare(
        'He put on his yellow hat.',
        'well he put on his hello',
        en,
      );
      expect(c.words[4], 'yellow');
      expect(c.states[4], WordState.wrong);
      expect(c.states[5], WordState.missing);
      expect(c.states.take(4), everyElement(WordState.right));
      expect(compare('Good morning.', 'dersi bitir', en).score, 0);
      expect(compare('Good morning.', '', en).score, 0);
    });
  });

  test('yarım kalan dinlemede yalnızca son kelimeler bağışlanır', () {
    List<String> bad(String heard) => compare(
      'The little boat is blue.',
      heard,
      en,
      cut: true,
    ).where((s) => s != WordState.right);
    expect(bad('the little boat is'), isEmpty);
    expect(bad('the little goat is'), ['boat']);
    expect(bad('the little'), ['boat', 'is', 'blue.']);
  });

  group('takılma', () {
    test('ilk hatada ve arka arkaya olmaz, en fazla 3, aynısı çıkmaz', () {
      final teaser = Teaser(TeaseLevel.low, en, random: Always());
      expect(teaser.onMistake(repeated: false), isNull);
      final said = [
        for (var i = 0; i < 20; i++) teaser.onMistake(repeated: true),
      ];
      expect(said.nonNulls, hasLength(3));
      expect(said.nonNulls.toSet(), hasLength(3));
      for (var i = 1; i < said.length; i++) {
        expect(said[i] != null && said[i - 1] != null, isFalse);
      }
    });

    test('kapalıyken ve susturulunca takılmaz, yine de över', () {
      final off = Teaser(TeaseLevel.off, en, random: Always());
      final muted = Teaser(TeaseLevel.normal, en, random: Always())
        ..muted = true;
      for (final t in [off, muted]) {
        expect(t.onMistake(repeated: true), isNull);
        expect(Teaser.praises, contains(t.praise()));
      }
    });

    test('rastgeledir; az, normalden seyrektir', () {
      int count(TeaseLevel level) => [
        for (var i = 0; i < 1000; i++)
          ?Teaser(level, en, random: Random(i)).onMistake(repeated: true),
      ].length;
      expect(count(TeaseLevel.low), inInclusiveRange(250, 450));
      expect(count(TeaseLevel.normal), inInclusiveRange(600, 800));
    });
  });

  group('kelimeler', () {
    final now = DateTime(2027, 1, 1, 20);

    test('aralık doğru bildikçe açılır, sonunda biter', () async {
      final store = LessonStore(FakeStore());
      await store.learn(en, '“Though,”', 'Even though.', now);
      expect(await store.due(en, now), isEmpty);
      var day = now;
      for (final wait in LessonStore.days) {
        day = DateTime(day.year, day.month, day.day + wait);
        final due = await store.due(en, day);
        expect(due.single.word, 'though');
        expect(await store.due(Language.german, day), isEmpty);
        await store.knew(due.single, day);
      }
      expect(await store.words(), isEmpty);
    });

    test('takılma ayarı az başlar ve saklanır', () async {
      final store = LessonStore(FakeStore());
      expect(await store.tease(), TeaseLevel.low);
      await store.setTease(TeaseLevel.off);
      expect(await store.tease(), TeaseLevel.off);
    });
  });

  test('ders komutları', () {
    for (final (text, command) in [
      ('dersi bitir', LessonCommand.finish),
      ('Dalga geçme!', LessonCommand.mute),
      ('geç', LessonCommand.skip),
      ('bir daha', LessonCommand.repeat),
      ('yavaş söyle', LessonCommand.slower),
      ("112'yi ara", LessonCommand.emergency),
      ('annemi ara', null),
    ]) {
      expect(parseLessonCommand(text), command, reason: text);
    }
  });

  group('ders', () {
    late FakeVoice voice;
    late FakePhone phone;
    late FakeFolder folder;
    late LessonStore store;
    late Lessons lessons;
    final now = DateTime(2027, 1, 1, 20);

    setUp(() {
      voice = FakeVoice();
      phone = FakePhone();
      folder = FakeFolder()..files['ingilizce/materyal/ornek.srt'] = sample;
      store = LessonStore(FakeStore());
      lessons = Lessons(
        voice: voice,
        planner: TaskPlanner(
          phone,
          notes: Notes(FakeStore()),
          lists: Lists(FakeStore()),
          memory: Notes.memory(FakeStore()),
          now: () => now,
        ),
        store: store,
        library: Library(folder, FakeStore()),
      );
    });

    Future<LibraryItem> item() async =>
        (await lessons.library.scan(en))[Shelf.material]!.first;

    Lesson make(List<LessonLine> lines, {Teaser? teaser, String? file}) =>
        Lesson(
          voice: voice,
          planner: lessons.planner,
          store: store,
          library: lessons.library,
          language: en,
          title: 'x',
          lines: lines,
          teaser: teaser ?? Teaser(TeaseLevel.off, en),
          file: file,
          gap: Duration.zero,
        );

    Future<void> shadow(Lesson lesson, List<Object> script) async {
      voice.script.addAll(script);
      unawaited(lesson.start(LessonMode.shadow));
      await pumpEventQueue(times: 300);
    }

    test('örnek klasördeki README ders sayılmaz', () async {
      folder.files['ingilizce/materyal/README.md'] = sample;
      folder.files['ingilizce/yontem/README.md'] = sample;
      final shelves = await lessons.library.scan(en);
      expect(shelves[Shelf.material]!.map((i) => i.name), ['ornek.srt']);
      expect(shelves[Shelf.method], isEmpty);
    });

    test('doğru tekrar edilince ilerler, kaldığı yer saklanır', () async {
      final lesson = await lessons.open(en, await item());
      expect(lesson.lines, hasLength(10));
      await shadow(lesson, [
        'every morning the old baker opens his window',
        'he listens to the sea and smiles',
      ]);
      expect(lesson.index, 2);
      expect(voice.ears, everyElement('en-US'));
      expect(voice.said[1], (
        'Every morning, the old baker opens his window.',
        'en-US',
        1.0,
      ));
      expect(folder.isAwake, isTrue);
      await lesson.pause();
      expect(folder.isAwake, isFalse);
      expect(voice.open, isNull);

      final next = await lessons.open(en, await item());
      expect(next.lines.first.text, '"Good morning, little boat!" he says.');
      expect(next.lines, hasLength(8));
    });

    test(
      'ses dosyası varsa cümle zamanıyla çalınır, çalamazsa okunur',
      () async {
        folder.files['ingilizce/materyal/ornek.mp3'] = sample;
        final lesson = await lessons.open(en, await item());
        await shadow(lesson, []);
        expect(voice.clips.single, (
          'content://ingilizce/materyal/ornek.mp3',
          850,
          3775,
          1.0,
        ));
        expect(voice.spoken, ['Dinle, sonra aynısını söyle.']);
        await lesson.pause();
        voice.noClips = true;
        await shadow(lesson, []);
        expect(voice.spoken.last, startsWith('Every morning'));
        expect(lesson.notice, contains('ben okuyorum'));
        await lesson.pause();
      },
    );

    test(
      'yanlış kelime: önce yavaş, ikincide takılır, düzelince över',
      () async {
        final lesson = make(const [
          LessonLine('The old boat is blue.'),
          LessonLine('He is here.'),
        ], teaser: Teaser(TeaseLevel.low, en, random: Always()));
        await shadow(lesson, [
          'the old goat is blue',
          'the old coat is blue',
          'the old boat is blue',
        ]);
        const tease = 'Kanka o kelime sana ne yaptı?';
        expect(voice.said.skip(1), [
          ('The old boat is blue.', 'en-US', 1.0),
          ('Yanlış çıkan:', 'tr-TR', 1.0),
          ('boat', 'en-US', Lesson.slow),
          ('The old boat is blue.', 'en-US', Lesson.slow),
          (tease, 'tr-TR', 1.0),
          ('Yanlış çıkan:', 'tr-TR', 1.0),
          ('boat', 'en-US', Lesson.slow),
          ('The old boat is blue.', 'en-US', Lesson.slow),
          (Teaser.praises.first, 'tr-TR', 1.0),
          ('He is here.', 'en-US', 1.0),
        ]);
        expect((await store.words()).single.word, 'boat');
        expect(lesson.hard, ['boat']);
        await lesson.pause();
      },
    );

    test('üç denemede olmazsa geçer; kelime sonra düzelirse över', () async {
      final lesson = make(const [
        LessonLine('The boat is blue.'),
        LessonLine('My boat is old.'),
      ]);
      await shadow(lesson, [
        ...List.filled(3, 'the goat is blue'),
        'my boat is old',
      ]);
      expect(Teaser.praises, contains(voice.spoken[voice.spoken.length - 2]));
      expect(voice.spoken.last, contains('Ders bitti. 2 cümle'));
      expect(lesson.phase, LessonPhase.done);
    });

    test('cümleye benzemeyen söz Türkçe dinlenir: dersi bitir', () async {
      final lesson = make(const [LessonLine('The boat is blue.')]);
      await shadow(lesson, ['dare see beat here', 'dersi bitir']);
      expect(voice.ears, ['en-US', 'tr-TR']);
      expect(lesson.phase, LessonPhase.done);
      expect(lesson.practised, 0);
    });

    test('dalga geçme o ders susturur', () async {
      final lesson = make(const [
        LessonLine('The boat is blue.'),
      ], teaser: Teaser(TeaseLevel.normal, en, random: Always()));
      await shadow(lesson, [
        'doll guy get me',
        'dalga geçme',
        'the goat is blue',
        'the goat is blue',
      ]);
      expect(lesson.teaser.muted, isTrue);
      expect(voice.spoken, isNot(contains('Kanka o kelime sana ne yaptı?')));
      await lesson.pause();
    });

    test('112 açık, telefon işleri kapalı', () async {
      var lesson = make(const [LessonLine('The boat is blue.')]);
      await shadow(lesson, ['call mom now', 'annemi ara']);
      expect(phone.done, isEmpty);
      await lesson.pause();
      voice.open = null;
      lesson = make(const [LessonLine('The boat is blue.')]);
      await shadow(lesson, ['use on a key', "112'yi ara"]);
      expect(phone.done, ['çevir 112']);
      expect(lesson.phase, LessonPhase.paused);
      await lesson.press(LessonCommand.emergency);
      expect(phone.done, hasLength(2));
    });

    test('sonucu atılan İngilizce söz yine değerlendirilir', () async {
      final lesson = make(const [LessonLine('The boat is blue.')]);
      await shadow(lesson, [const Cut('the boat is')]);
      expect(lesson.phase, LessonPhase.done);
      expect(lesson.practised, 1);
    });

    test('üç sessizlikte ara verir, kaldığı yerden sürer', () async {
      final lesson = make(const [LessonLine('The boat is blue.')]);
      await shadow(lesson, [silence, silence, silence]);
      expect(lesson.phase, LessonPhase.paused);
      expect(lesson.notice, contains('ara verdim'));
      expect(voice.releases, 1);
      await shadow(lesson, ['the boat is blue']);
      expect(lesson.phase, LessonPhase.done);
    });

    test('düğmeler: yavaş, geç, bitir', () async {
      final lesson = make(const [
        LessonLine('The boat is blue.'),
        LessonLine('He is here.'),
      ]);
      await shadow(lesson, []);
      await lesson.press(LessonCommand.slower);
      await pumpEventQueue();
      expect(voice.said.last, ('The boat is blue.', 'en-US', Lesson.slow));
      await lesson.press(LessonCommand.skip);
      await pumpEventQueue();
      expect(lesson.index, 1);
      await lesson.press(LessonCommand.finish);
      await pumpEventQueue();
      expect(lesson.phase, LessonPhase.done);
      expect(voice.open, isNull);
    });

    test('yalnızca dinle mikrofonu açmaz', () async {
      final lesson = make(const [
        LessonLine('The boat is blue.'),
        LessonLine('He is here.'),
      ]);
      await lesson.start(LessonMode.listen);
      expect(voice.listens, 0);
      expect(lesson.practised, 2);
      expect(lesson.phase, LessonPhase.done);
    });

    test('tekrar zamanı gelen kelime önce sorulur', () async {
      await store.learn(en, 'boat', 'The boat is blue.', DateTime(2026, 12, 1));
      await store.learn(en, 'sea', 'The sea is calm.', DateTime(2026, 12, 2));
      final lesson = await lessons.open(en, null);
      expect(lesson.lines, hasLength(2));
      await shadow(lesson, ['the boat is blue', 'the tea is calm']);
      final words = {for (final w in await store.words()) w.word: w.box};
      expect(words, {'boat': 1, 'sea': 0});
      await lesson.pause();
      expect(await store.due(en, now), isEmpty);
    });

    testWidgets('ekran küçük telefona sığar, kelimeye dokunulur', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(320, 560)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final lesson = make(const [
        LessonLine('The old boat is very blue.'),
      ], teaser: Teaser(TeaseLevel.normal, en, random: Always()));
      await tester.pumpWidget(MaterialApp(home: LessonScreen(lesson: lesson)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('old'));
      await tester.pumpAndSettle();
      expect((await store.words()).single.word, 'old');
      voice.script.addAll(List.filled(2, 'the old goat is very blue'));
      await tester.tap(find.text('Tekrarla'));
      await tester.pumpAndSettle();
      expect(find.text('Dalga geçme'), findsOneWidget);
      expect(find.textContaining('Duyduğum'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Dalga geçme'));
      await tester.pumpAndSettle();
      expect(find.text('Dalga geçme'), findsNothing);
      await tester.tap(find.text('Dersi bitir'));
      await tester.pumpAndSettle();
      expect(find.text('Kütüphaneye dön'), findsOneWidget);
    });
  });
}
