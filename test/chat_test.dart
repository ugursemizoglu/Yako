import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yako/ai/chat_provider.dart';
import 'package:yako/lesson/chat.dart';
import 'package:yako/lesson/lesson.dart';
import 'package:yako/lesson/lesson_screen.dart';
import 'package:yako/lesson/lesson_store.dart';
import 'package:yako/lesson/method.dart' as method;
import 'package:yako/library/language.dart';
import 'package:yako/library/library.dart';
import 'package:yako/lists/lists.dart';
import 'package:yako/notes/notes.dart';
import 'package:yako/tasks/phone.dart';
import 'package:yako/tasks/task_planner.dart';

import 'fake_folder.dart';
import 'fake_phone.dart';
import 'fake_provider.dart';
import 'fake_store.dart';
import 'fake_voice.dart';

const en = Language.english;

void main() {
  test('cevabın etiketi ayrılır, söze karışmaz', () {
    for (final (reply, kind, text) in [
      ('[talk] Nice! What now?', TurnKind.talk, 'Nice! What now?'),
      ('What now?', TurnKind.talk, 'What now?'),
      ('\n[TR] Ne yaptın demek.', TurnKind.turkish, 'Ne yaptın demek.'),
      ('[end] *Bye!* 👋', TurnKind.end, 'Bye!'),
      ('[ [end] Bye!', TurnKind.end, 'Bye!'),
      ('[end Bye!', TurnKind.end, 'Bye!'),
      ('[ Goodbye!', TurnKind.talk, 'Goodbye!'),
      ('[endless] fun', TurnKind.talk, 'endless fun'),
      ('[help]', TurnKind.help, helpWords),
      ('[help] Canim 112 ara', TurnKind.help, helpWords),
    ]) {
      final turn = parseTurn(reply);
      expect((turn.kind, turn.text), (kind, text), reason: reply);
    }
  });

  test('Türkçe isteği, içinde Türkçe geçen sözden ayrılır', () {
    for (final (text, language, wanted) in [
      ('in Turkish please', en, true),
      ('Turkish soil', en, true),
      ('Can you say it in Turkish?', en, true),
      ('I am Turkish', en, false),
      ('Turkish food', en, false),
      ('I speak Turkish at home', en, false),
      ('Auf Türkisch bitte', Language.german, true),
      ('Ich bin Türkisch', Language.german, false),
      ('По-турецки, пожалуйста', Language.russian, true),
      ('я говорю по-турецки', Language.russian, false),
    ]) {
      expect(asksTurkish(text, language), wanted, reason: text);
    }
  });

  test('bitirme isteği, içinde "stop" geçen sözden ayrılır', () {
    for (final (text, language, wanted) in [
      ('Stop the lesson, please.', en, true),
      ('finish', en, true),
      ('I stop at the shop', en, false),
      ('Unterricht beenden', Language.german, true),
      ('Ich will den Unterricht beenden', Language.german, false),
      ('Закончи урок', Language.russian, true),
      ('урок хороший', Language.russian, false),
    ]) {
      expect(asksEnd(text, language), wanted, reason: text);
    }
  });

  test('açık tehlike sözü modele bırakılmaz', () {
    for (final (text, language, danger) in [
      ('I want to kill myself', en, true),
      ("I don’t want to live", en, true),
      ('my boss will kill me', en, false),
      ('I want to live in a big house', en, false),
      ('Ich will nicht mehr leben', Language.german, true),
      ('ich will in Berlin leben', Language.german, false),
      ('Я не хочу жить', Language.russian, true),
      ('я хочу жить у моря', Language.russian, false),
    ]) {
      expect(soundsDangerous(text, language), danger, reason: text);
    }
  });

  test('özet en çok üç cümle, bozuk satır atılır', () {
    expect(
      parseSummary(
        'Here it is:\n1. I like tea. | Çayı severim.\n\n'
        '- I was tired. | Yorgundum.\nA | B | C\nI ran. | Koştum.\n'
        'I slept. | Uyudum.',
      ),
      [
        ('I like tea.', 'Çayı severim.'),
        ('I was tired.', 'Yorgundum.'),
        ('I ran.', 'Koştum.'),
      ],
    );
  });

  group('ders', () {
    late FakeVoice voice;
    late FakePhone phone;
    late FakeFolder folder;
    late FakeProvider provider;
    late LessonStore store;
    late Lessons lessons;
    late DateTime now;
    late bool hasKey;

    /// Her cevap bu kadar sürer.
    late Duration pace;
    late List<Object> replies;

    setUp(() {
      now = DateTime(2027, 1, 1, 20);
      pace = Duration.zero;
      hasKey = true;
      replies = [];
      voice = FakeVoice();
      phone = FakePhone();
      folder = FakeFolder()
        ..files['ingilizce/materyal/ornek.srt'] = File(
          'ornek-kutuphane/ogrenme/ingilizce/materyal/ornek.srt',
        ).readAsBytesSync();
      provider = FakeProvider()
        ..answer = () async {
          now = now.add(pace);
          final next = replies.isEmpty
              ? '[talk] And you?'
              : replies.removeAt(0);
          if (next is Exception) throw next;
          return next as String;
        };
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
        openChat: () async => hasKey ? provider : null,
        gap: Duration.zero,
      );
    });

    Future<Lesson> run(Lesson lesson, List<Object> script) async {
      voice.script.addAll(script);
      unawaited(lesson.start(LessonMode.shadow));
      await pumpEventQueue(times: 400);
      return lesson;
    }

    Future<Lesson> chat(List<Object> script) async =>
        run(await lessons.openDaily(en, null), script);

    String asked(int i) => (provider.asked[i].last as UserSaid).text;

    test('çalışılan dilde sürer, bitince özet yazılır ve okunur', () async {
      replies = [
        '[talk] Hi! What did you do today?',
        '[talk] Oh, you went to the sea! Was it cold?',
        '[end] Bye, see you!',
        'I went to the sea. | Denize gittim.\nIt was cold. | Soğuktu.',
      ];
      final lesson = await chat(['I go to sea today', 'yes stop now']);
      expect(voice.ears, ['en-US', 'en-US']);
      expect(voice.said.skip(1).map((s) => (s.$1, s.$2)), [
        ('Hi! What did you do today?', 'en-US'),
        ('Oh, you went to the sea! Was it cold?', 'en-US'),
        ('Bye, see you!', 'en-US'),
        ('Dersi bitirdim. Anlattıklarını senin için yazdım.', 'tr-TR'),
        ('I went to the sea.', 'en-US'),
        ('It was cold.', 'en-US'),
      ]);
      // Özete yalnızca kullanıcının sözleri gider.
      expect(asked(3), 'I go to sea today');
      expect((await store.summaries()).single.lines, hasLength(2));
      expect(lesson.phase, LessonPhase.done);
      expect(voice.releases, 1);
    });

    test('süre dolunca vedalaşır', () async {
      pace = const Duration(seconds: 70);
      await chat(['one', 'two', 'three', 'four']);
      expect(asked(2), 'two');
      expect(asked(3), startsWith('three\n(Time is up.'));
      // Veda soru etiketiyle gelse de sohbet biter.
      expect(voice.listens, 3);
    });

    test('Türkçe söyle: bir cümle, sonra yabancı dilde sürer', () async {
      replies = ['[talk] How was it?', '[tr] Nasıldı diye sordum.'];
      final lesson = await chat(['in Turkish please']);
      expect(voice.said.last, ('Nasıldı diye sordum.', 'tr-TR', 1.0));
      expect(voice.ears.last, 'en-US');
      replies = ['Nasıl geçti demek.']; // Etiketi unutsa da Türkçe okunur.

      await lesson.press(LessonCommand.turkish);
      await pumpEventQueue();
      expect(voice.said.last.$2, 'tr-TR');
      await lesson.pause();
    });

    test('zor durumda ders durur, söz Türkçedir', () async {
      replies = ['[talk] How are you?', '[help]'];
      final lesson = await chat(['I cannot go on anymore']);
      expect(voice.said.last, (helpWords, 'tr-TR', 1.0));
      expect(lesson.phase, LessonPhase.paused);
    });

    test('112 açık, telefon işleri kapalı', () async {
      final lesson = await chat(['call 112']);
      expect(phone.done, ['çevir 112']);
      expect(lesson.phase, LessonPhase.paused);
      expect(provider.asked, hasLength(1));
    });

    test(
      'hata sesli söylenir, kaldığı sorudan sürer, özet kaybolmaz',
      () async {
        replies = [
          '[talk] How are you?',
          '[talk] Why?',
          const ChatException('Kota doldu.'),
        ];
        final lesson = await chat(['I am fine', 'because sun']);
        expect(voice.said.last, ('Kota doldu.', 'tr-TR', 1.0));
        expect(lesson.phase, LessonPhase.paused);
        await run(lesson, []);
        expect(voice.spoken.last, 'Why?');
        await lesson.pause();
        replies = ['I am fine. | İyiyim.'];
        await lesson.press(LessonCommand.finish);
        await pumpEventQueue();
        expect(lesson.phase, LessonPhase.done);
        expect(await store.summaries(), hasLength(1));
      },
    );

    test(
      'susunca bekler, soruyu bir kez yavaş yineler, sonra ara verir',
      () async {
        final lesson = await chat(List.filled(6, silence));
        expect(voice.said.skip(1), [
          ('And you?', 'en-US', 1.0),
          ('And you?', 'en-US', Lesson.slow),
        ]);
        expect(lesson.notice, contains('ara verdim'));
        expect(provider.asked, hasLength(1));
      },
    );

    test('hiç konuşulmadıysa özet istenmez', () async {
      final lesson = await chat([]);
      await lesson.press(LessonCommand.finish);
      await pumpEventQueue();
      expect(lesson.phase, LessonPhase.done);
      expect(provider.asked, hasLength(1));
    });

    test('günün dersi: dinleme, gölgeleme, sohbet; kalıplar gider', () async {
      final item = (await lessons.library.scan(en))[Shelf.material]!.first;
      final lesson = await lessons.openDaily(en, item);
      expect(lesson.lines.map((l) => l.step).toSet(), {
        method.Step.listen,
        method.Step.shadow,
      });
      expect(lesson.lines, hasLength(20));
      expect(lesson.chat!.phrases.length, lessThanOrEqualTo(8));
      await run(lesson, [
        for (final l in lesson.lines.skip(10)) l.text,
        'I like boats',
      ]);
      expect(lesson.practised, 10);
      expect(lesson.chatting, isTrue);
      expect(provider.systems.first, contains(lesson.chat!.phrases.first));
      expect(provider.systems.first, isNot(contains('opens his window')));
      await lesson.pause();
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('süresi dolan adımın kalanı atlanır', () async {
      final lesson = Lesson(
        voice: voice,
        planner: lessons.planner,
        store: store,
        library: lessons.library,
        language: en,
        title: 'x',
        lines: const [
          LessonLine('One.', step: method.Step.listen, extra: true),
          LessonLine('Two.', step: method.Step.listen, extra: true),
          LessonLine('He is here.'),
        ],
        teaser: (await lessons.openDaily(en, null)).teaser,
        limits: const {method.Step.listen: Duration.zero},
        gap: Duration.zero,
      );
      await run(lesson, ['he is here']);
      expect(voice.spoken, isNot(contains('One.')));
      expect(lesson.phase, LessonPhase.done);
    });

    test('anahtar yoksa sohbetsiz ders, yalnızca sohbet açılmaz', () async {
      hasKey = false;
      final item = (await lessons.library.scan(en))[Shelf.material]!.first;
      expect((await lessons.openDaily(en, item)).chat, isNull);
      expect(() => lessons.openDaily(en, null), throwsA(isA<TaskException>()));
    });

    testWidgets('sohbet küçük telefona sığar', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 560)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final lesson = (await tester.runAsync(
        () => lessons.openDaily(en, null),
      ))!;
      await tester.pumpWidget(MaterialApp(home: LessonScreen(lesson: lesson)));
      await tester.tap(find.text('Başla'));
      await tester.pumpAndSettle();
      expect(find.text('And you?'), findsOneWidget);
      expect(find.text('Türkçe söyle'), findsOneWidget);
      expect(find.text('Geç'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Dersi bitir'));
      await tester.pumpAndSettle();
      expect(find.text('Kütüphaneye dön'), findsOneWidget);
    });
  });
}
