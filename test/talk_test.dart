import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yako/ai/chat_provider.dart';
import 'package:yako/backup/backup.dart';
import 'package:yako/lesson/lesson.dart';
import 'package:yako/lesson/lesson_store.dart';
import 'package:yako/library/language.dart';
import 'package:yako/library/library.dart';
import 'package:yako/lists/lists.dart';
import 'package:yako/memory/memory_section.dart';
import 'package:yako/notes/notes.dart';
import 'package:yako/settings/key_store.dart';
import 'package:yako/talk/talk_controller.dart';
import 'package:yako/talk/talk_screen.dart';
import 'package:yako/tasks/phone.dart';
import 'package:yako/tasks/task_planner.dart';
import 'package:yako/voice/voice.dart';
import 'package:yako/wake/wake.dart';
import 'package:yako/wake/wake_section.dart';

import 'fake_files.dart';
import 'fake_folder.dart';
import 'fake_model.dart';
import 'fake_phone.dart';
import 'fake_provider.dart';
import 'fake_store.dart';
import 'fake_voice.dart';

String textOf(ChatMessage m) => switch (m) {
  UserSaid(:final text) || YakoSaid(:final text) => text,
  TasksDone(:final results) => results.join(' / '),
};

class FakeKeyStore implements KeyStore {
  String? key;

  @override
  Future<String?> read() async => key;
  @override
  Future<void> write(String value) async => key = value;
  @override
  Future<void> delete() async => key = null;
}

class FakeWake implements Wake {
  WakeStatus now = const WakeStatus();
  bool allowMic = true;
  bool resting = false;

  @override
  void Function()? onWoken;
  @override
  Future<bool> rest(bool on) async {
    resting = on;
    return now.enabled;
  }

  @override
  Future<WakeStatus> status() async => now;
  @override
  Future<WakeStatus> enable() async =>
      now = WakeStatus(enabled: allowMic, mic: allowMic);
  @override
  Future<WakeStatus> disable() async => now = const WakeStatus(mic: true);
  @override
  Future<void> openAssistant() async => now = const WakeStatus(assistant: true);
  @override
  Future<void> openPermission() async =>
      now = const WakeStatus(enabled: true, mic: true, canOpen: true);
}

void main() {
  late FakeVoice voice;
  late FakeProvider provider;
  late TalkController talk;
  late FakePhone phone;
  late TaskPlanner planner;
  late FakeFiles files;
  late Backup backup;
  late Lessons lessons;

  setUp(() {
    voice = FakeVoice();
    provider = FakeProvider();
    phone = FakePhone();
    files = FakeFiles();
    final notes = Notes(FakeStore());
    final lists = Lists(FakeStore());
    final memory = Notes.memory(FakeStore());
    final words = LessonStore(FakeStore());
    backup = Backup(
      phone: phone,
      notes: notes,
      lists: lists,
      memory: memory,
      words: words,
      files: files,
    );
    planner = TaskPlanner(
      phone,
      notes: notes,
      lists: lists,
      memory: memory,
      now: () => DateTime(2026, 12, 31, 21, 30),
    );
    lessons = Lessons(
      voice: voice,
      planner: planner,
      store: words,
      library: Library(FakeFolder(), FakeStore()),
    );
    talk = TalkController(
      voice: voice,
      openProvider: () async => provider,
      planner: planner,
      retryDelay: Duration.zero,
    );
  });

  test('düğmesiz, art arda konuşur ve önceki sözleri hatırlar', () async {
    voice.script.addAll(['selam', 'nasılsın']);
    unawaited(talk.start());
    await pumpEventQueue();
    expect(voice.spoken, ['merhaba', 'merhaba']);
    expect(provider.asked.last.map(textOf), ['selam', 'merhaba', 'nasılsın']);
    expect(talk.phase, TalkPhase.listening);
  });

  test('sessizlikte hata göstermeden dinlemeyi sürdürür', () async {
    voice.script.addAll([...List.filled(10, silence), 'selam']);
    unawaited(talk.start());
    await pumpEventQueue(times: 200);
    expect(voice.spoken, ['merhaba']);
    expect(talk.notice, isNull);
  });

  testWidgets('30 saniye sessizlikte uyur, Hey Yako ile uyanır', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final wake = FakeWake()..now = const WakeStatus(enabled: true, mic: true);
    voice.script.addAll([silence, 'selam', silence]);
    await tester.pumpWidget(
      MaterialApp(
        home: TalkScreen(
          controller: talk,
          keyStore: FakeKeyStore(),
          wake: wake,
          backup: backup,
          lessons: lessons,
          model: FakeModel(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 29));
    expect(talk.phase, TalkPhase.listening);
    expect(wake.resting, isFalse);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(talk.resting, isTrue);
    expect(wake.resting, isTrue);
    expect(voice.open, isNull);
    expect(find.text('"Hey Yako" de veya bas'), findsOneWidget);

    wake.onWoken!();
    await tester.pumpAndSettle();
    expect(talk.phase, TalkPhase.listening);
    expect(wake.resting, isFalse);

    // Uyurken ayarlara girilirse mikrofon tamamen bırakılır.
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(wake.resting, isTrue);
    await tester.tap(find.byTooltip('Ayarlar'));
    await tester.pumpAndSettle();
    expect(wake.resting, isFalse);
    expect(talk.phase, TalkPhase.idle);
  });

  test('ses hizmeti sürekli bozuksa durup söyler', () async {
    voice.script.addAll(List.filled(TalkController.maxHiccups, hiccup));
    await talk.start();
    expect(talk.notice, 'tökezledim');
    expect(talk.phase, TalkPhase.idle);
  });

  test('izin yoksa tekrar denemez', () async {
    voice.script.add(const VoiceException('izin yok'));
    await talk.start();
    expect(voice.listens, 1);
    expect(talk.notice, 'izin yok');
  });

  test('düşünürken düğmeye basmak cevabı kaybettirmez', () async {
    final reply = Completer<String>();
    provider.answer = () => reply.future;
    voice.script.add('yako nasılsın');
    unawaited(talk.start());
    await pumpEventQueue();
    expect(talk.phase, TalkPhase.thinking);
    await talk.press();
    reply.complete('iyiyim');
    await pumpEventQueue();
    expect(voice.spoken, ['iyiyim']);
  });

  test('konuşurken basınca susar ve dinlemeye döner', () async {
    voice.speaking = Completer();
    voice.script.add('selam');
    unawaited(talk.start());
    await pumpEventQueue();
    expect(talk.phase, TalkPhase.speaking);
    await talk.press();
    await pumpEventQueue();
    expect(talk.phase, TalkPhase.listening);
  });

  test('ara verilir ve yeniden başlatılır', () async {
    unawaited(talk.start());
    await pumpEventQueue();
    await talk.press();
    expect(talk.phase, TalkPhase.idle);
    expect(voice.open, isNull);

    voice.script.add('döndüm');
    unawaited(talk.press());
    await pumpEventQueue();
    expect(voice.spoken, ['merhaba']);
    expect(talk.phase, TalkPhase.listening);
  });

  test('uygulama kapanınca geç gelen cevap okunmaz', () async {
    final reply = Completer<String>();
    provider.answer = () => reply.future;
    voice.script.add('selam');
    unawaited(talk.start());
    await pumpEventQueue();
    await talk.stop();
    reply.complete('geç kaldım');
    await pumpEventQueue();
    expect(voice.spoken, isEmpty);
    expect(voice.listens, 1);
  });

  test('geçmiş sınırlı kalır ve kullanıcı sözüyle başlar', () async {
    voice.script.addAll(List.filled(15, 'selam'));
    unawaited(talk.start());
    await pumpEventQueue(times: 300);
    expect(provider.asked, hasLength(15));
    expect(provider.asked.last, hasLength(TalkController.historyLimit + 1));
    expect(provider.asked.last.first, isA<UserSaid>());
  });

  test('anahtar yoksa dinlemez', () async {
    talk = TalkController(
      voice: voice,
      openProvider: () async => null,
      planner: planner,
    );
    await talk.start();
    expect(talk.notice, contains('anahtar'));
    expect(voice.spoken.single, contains('anahtar'));
    expect(voice.listens, 0);
    expect(talk.phase, TalkPhase.idle);
  });

  test('yapay zeka hatası gösterilir, soru geçmişe girmez', () async {
    provider.answer = () async => throw const ChatException('sınır doldu');
    voice.script.add('selam');
    await talk.start();
    expect(talk.notice, 'sınır doldu');
    expect(voice.spoken, ['sınır doldu']);
    expect(talk.said, isEmpty);
    expect(talk.phase, TalkPhase.idle);

    provider.answer = () async => 'tamam';
    voice.script.add('selam');
    unawaited(talk.start());
    await pumpEventQueue();
    expect(talk.notice, isNull);
    expect(provider.asked.last, hasLength(1));
  });

  test('beklenmedik hata sessiz kalmaz', () async {
    provider.answer = () async => throw StateError('x');
    voice.script.add('selam');
    await talk.start();
    expect(talk.notice, contains('Beklenmedik'));
    expect(talk.phase, TalkPhase.idle);
  });

  test('biçim işaretleri ve emoji okunmaz', () {
    expect(
      forSpeech('**Selam** 😊\n\nşapkam 1 numara!'),
      'Selam şapkam 1 numara!',
    );
  });

  test('duygu etiketi okunmaz, hale yansır, geçmişte kalır', () async {
    provider.answer = () async => '[dert] Yanındayım.';
    voice.script.addAll(['üzgünüm', 'evet']);
    unawaited(talk.start());
    await pumpEventQueue();
    expect(voice.spoken.first, 'Yanındayım.');
    expect(talk.feeling, Feeling.trouble);
    expect(talk.mouth.value, 0.7);
    expect(textOf(provider.asked.last[1]), '[dert] Yanındayım.');
  });

  test('ciddi konuda kanka denmez', () {
    for (final (reply, body) in [
      ('[dert] Kanka, bunu duydum.', 'Bunu duydum.'),
      ('[dert] Kanka içim yandı.', 'İçim yandı.'),
      ('[dert] Hadi ya, çok üzüldüm kanka.', 'Çok üzüldüm.'),
      ('[dert] Başın sağ olsun kanka, üzüldüm.', 'Başın sağ olsun, üzüldüm.'),
      ('[dert] Üzüldüm. Kanka, buradayım.', 'Üzüldüm. Buradayım.'),
      ('[dert] Kankalar seni sever.', 'Kankalar seni sever.'),
      ('[neşe] Helal kanka!', 'Helal kanka!'),
    ]) {
      expect(splitFeeling(reply).$2, body);
    }
  });

  test('duygu etiketi ayrılır', () {
    expect(splitFeeling('[neşe] Yaşasın!'), (Feeling.joy, 'Yaşasın!'));
    expect(splitFeeling('\n[Sakin]Tamam'), (Feeling.calm, 'Tamam'));
    expect(splitFeeling('[şaşkın] Aa'), (Feeling.calm, 'Aa'));
    expect(splitFeeling('Etiketsiz'), (Feeling.calm, 'Etiketsiz'));
  });

  group('hatırlatma', () {
    final reminder = Reminder(3, DateTime(2026, 12, 31, 21, 30), 'su iç');
    const question = 'Hatırlatma: su iç. Tamam mı, erteleyeyim mi?';

    for (final (answers, done) in [
      (<Object>['tamam'], 'tamam 3'),
      (<Object>['ertele'], 'ertele 3'),
      (<Object>['ne', 'on dakika sonra'], 'ertele 3'),
      (<Object>[silence, silence, silence], null),
    ]) {
      test('dinlerken söylenir, cevap: $answers', () async {
        unawaited(talk.start());
        await pumpEventQueue();
        voice.script.addAll(answers);
        expect(phone.onReminder!(reminder), isTrue);
        await pumpEventQueue(times: 100);
        expect(voice.spoken.first, question);
        expect(phone.done, [?done]);
        expect(provider.asked, isEmpty);
        expect(talk.phase, TalkPhase.listening);
        expect(talk.pending, isNull);
      });
    }

    test('cevap verirken gelirse cevap bölünmez', () async {
      voice.speaking = Completer();
      voice.script.addAll(['selam', 'tamam']);
      unawaited(talk.start());
      await pumpEventQueue();
      expect(phone.onReminder!(reminder), isTrue);
      await pumpEventQueue();
      expect(voice.spoken, ['merhaba']);
      await voice.stopSpeaking();
      await pumpEventQueue();
      expect(voice.spoken.take(2), ['merhaba', question]);
      expect(phone.done, ['tamam 3']);
    });

    test('sohbet yoksa telefona bırakılır', () {
      expect(phone.onReminder!(reminder), isFalse);
    });

    test('çıkılırsa cevap sayılmaz', () async {
      unawaited(talk.start());
      await pumpEventQueue();
      phone.onReminder!(reminder);
      await pumpEventQueue();
      expect(talk.phase, TalkPhase.confirming);
      await talk.stop();
      await pumpEventQueue();
      expect(phone.done, isEmpty);
    });
  });

  group('ders teklifi', () {
    final offer = Reminder(
      5,
      DateTime(2026, 12, 31, 20),
      'İngilizce dersi',
      study: 'ingilizce',
    );

    for (final (answer, done, opens) in [
      ('başlayalım', 'tamam 5', true),
      ('ertele', 'ertele 5', false),
      ('bugün olmaz', 'tamam 5', false),
      ('başlamayalım', 'tamam 5', false),
      ('ingilizce çalışalım', 'tamam 5', true),
    ]) {
      test('cevap: $answer', () async {
        final opened = <Language>[];
        talk.onStudy = (l) {
          opened.add(l);
          talk.stop();
        };
        unawaited(talk.start());
        await pumpEventQueue();
        voice.script.add(answer);
        expect(phone.onReminder!(offer), isTrue);
        await pumpEventQueue(times: 100);
        expect(voice.spoken.first, 'İngilizce vakti geldi. Başlayalım mı?');
        expect(phone.done, [done]);
        expect(opened, [if (opens) Language.english]);
        await talk.stop();
      });
    }

    test('ders açıkken sormaz', () async {
      talk.studying = true;
      expect(phone.onReminder!(offer), isTrue);
      await pumpEventQueue();
      expect(phone.done, ['tamam 5']);
      expect(voice.spoken, isEmpty);
    });
  });

  group('işler', () {
    void ask(String name, Map<String, dynamic> args) {
      voice.script.add('iş');
      provider.calls.add([ToolCall(name, args)]);
    }

    test('sesle onaylanan arama yapılır ve geçmişe girer', () async {
      ask('ara', {'kisi': 'Anne'});
      voice.script.addAll(['evet', 'teşekkürler']);
      unawaited(talk.start());
      await pumpEventQueue();
      expect(phone.done, ['ara 0535 000 00 00']);
      expect(voice.spoken.take(2), [
        'Anne aranacak. Onaylıyor musun?',
        'Arıyorum.',
      ]);
      expect(provider.asked.last.map(textOf), [
        'iş',
        'Anne arandı',
        '[sakin] Arıyorum.',
        'teşekkürler',
      ]);
    });

    for (final (name, answers) in [
      ('hayır', <Object>['hayır']),
      ('sessizlik', <Object>[silence, silence, silence]),
      ('anlaşılmayan söz', <Object>['hava', 'deniz', 'kum']),
    ]) {
      test('$name aramayı iptal eder', () async {
        ask('ara', {'kisi': 'Anne'});
        voice.script.addAll(answers);
        unawaited(talk.start());
        await pumpEventQueue(times: 100);
        expect(phone.done, isEmpty);
        expect(voice.spoken.last, 'Tamam, vazgeçtim.');
        expect(talk.phase, TalkPhase.listening);
        expect(talk.pending, isNull);
      });
    }

    for (final (answer, done) in [
      ('ücretsiz', 'git Bursa driving ücretsiz'),
      ('ücretli', 'git Bursa driving'),
      ('vazgeç', null),
    ]) {
      test('navigasyon sorusuna $answer', () async {
        ask('yol_tarifi', {'yer': 'Bursa'});
        voice.script.addAll(['şey', answer]);
        unawaited(talk.start());
        await pumpEventQueue(times: 100);
        expect(voice.spoken.take(2), [
          'Bursa için ücretli yoldan mı, ücretsizden mi?',
          'Ücretli mi, ücretsiz mi?',
        ]);
        expect(phone.done, [?done]);
      });
    }

    test('düğmeyle onay', () async {
      for (final yes in [true, false]) {
        ask('ara', {'kisi': 'Anne'});
        unawaited(talk.start());
        await pumpEventQueue();
        expect(talk.phase, TalkPhase.confirming);
        await talk.decide(yes);
        await pumpEventQueue();
        expect(phone.done, [if (yes) 'ara 0535 000 00 00']);
        phone.done.clear();
        await talk.stop();
      }
    });

    test('onay beklerken çıkılırsa aranmaz', () async {
      ask('ara', {'kisi': 'Anne'});
      unawaited(talk.start());
      await pumpEventQueue();
      await talk.stop();
      await pumpEventQueue();
      expect(phone.done, isEmpty);
      expect(talk.phase, TalkPhase.idle);
    });

    test('dinlen deyince uyur, seslenince uyanır', () async {
      phone.unlocks = false;
      ask('dinlen', {});
      await talk.start();
      expect(voice.spoken.single, contains('dinleniyorum'));
      expect(talk.resting, isTrue);
      expect(talk.phase, TalkPhase.idle);
      expect(voice.listens, 1);
      expect(voice.releases, 1);

      unawaited(talk.start());
      await pumpEventQueue();
      expect(talk.resting, isFalse);
      expect(talk.phase, TalkPhase.listening);
    });

    test('kapat kilitliyken de çalışır', () async {
      phone.unlocks = false;
      ask('kapat', {});
      unawaited(talk.start());
      await pumpEventQueue();
      expect(voice.spoken, ['Kapatıyorum.']);
      expect(phone.done, ['kapat']);
    });

    for (final (said, done) in [
      ('Kapat.', ['kapat']),
      ("112'yi ara", ['çevir 112']),
    ]) {
      test('"$said" kilitliyken ve yapay zekasız çalışır', () async {
        phone.unlocks = false;
        voice.script.add(said);
        unawaited(talk.start());
        await pumpEventQueue();
        expect(phone.done, done);
        expect(provider.asked, isEmpty);
      });
    }

    test('kilitliyken 112 için ne yapılacağı söylenir', () async {
      phone.isLocked = true;
      voice.script.add("112'yi ara");
      unawaited(talk.start());
      await pumpEventQueue();
      expect(voice.spoken, ['112 numarasını tuşla ve ara.']);
      expect(phone.done, ['çevir 112']);
    });

    test('ses bozuksa da 112 ekranı açılır', () async {
      phone.isLocked = true;
      voice.mute = true;
      voice.script.add("112'yi ara");
      unawaited(talk.start());
      await pumpEventQueue();
      expect(phone.done, ['çevir 112']);
    });

    test('dinlen yapay zekasız uyutur', () async {
      voice.script.add('Yako dinlen');
      await talk.start();
      expect(talk.resting, isTrue);
      expect(provider.asked, isEmpty);
    });

    test("onay sorusunda 112'yi ara, sorulan kişiyi aratmaz", () async {
      ask('ara', {'kisi': 'Anne'});
      voice.script.add("112'yi ara");
      unawaited(talk.start());
      await pumpEventQueue();
      expect(phone.done, ['çevir 112']);
      expect(voice.spoken, ['Anne aranacak. Onaylıyor musun?']);
    });

    test('kilit açılmazsa yapılmaz', () async {
      phone.unlocks = false;
      ask('uygulama_ac', {'ad': 'YouTube'});
      unawaited(talk.start());
      await pumpEventQueue();
      expect(phone.done, isEmpty);
      expect(voice.spoken.single, contains('kilidini aç'));
    });

    test('saat ekranı kısa süre öne geçince sohbet kesilmez', () async {
      phone.onRun = () {
        talk.stop();
        talk.start();
      };
      ask('alarm_kur', {'saat': 7, 'dakika': 0});
      unawaited(talk.start());
      await pumpEventQueue();
      expect(voice.spoken, ['Alarmı yarın 07:00 için kurdum.']);
      expect(talk.phase, TalkPhase.listening);
    });

    testWidgets('onay düğmeleri küçük ekrana sığar', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 560)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      ask('mesaj_yaz', {'kisi': 'Anne', 'metin': 'geç kalacağım ' * 12});
      await tester.pumpWidget(
        MaterialApp(
          home: TalkScreen(
            controller: talk,
            keyStore: FakeKeyStore(),
            wake: FakeWake(),
            backup: backup,
            lessons: lessons,
            model: FakeModel(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('0535 000 00 00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Evet'));
      await tester.pumpAndSettle();
      expect(phone.done.single, startsWith('wa 905350000000 geç'));
      await talk.stop();
    });
  });

  test('İngilizce çalışalım deyince yapay zekasız ders açılır', () async {
    final opened = <Language>[];
    talk.onStudy = opened.add;
    voice.script.addAll(['hadi İngilizce çalışalım', 'rusça dersini başlat']);
    unawaited(talk.start());
    await pumpEventQueue();
    expect(opened, [Language.english, Language.russian]);
    expect(provider.asked, isEmpty);
  });

  group('hafıza', () {
    test('sohbette bilinir, unutulunca geçmişten de silinir', () async {
      provider.calls.addAll([
        [
          const ToolCall('hafizaya_al', {'bilgi': 'Kızımın adı Elif'}),
        ],
        [
          const ToolCall('hafizadan_sil', {'hangi': 'Kızımın adı Elif'}),
        ],
      ]);
      voice.script.addAll(['kızım Elif, unutma', 'bunu unut', 'kızım kim']);
      unawaited(talk.start());
      await pumpEventQueue(times: 200);
      expect(provider.systems[0], isNot(contains('Elif')));
      expect(provider.systems[1], contains('- Kızımın adı Elif'));
      expect(provider.systems[2], isNot(contains('Elif')));
      expect(provider.asked[2].map(textOf), ['kızım kim']);
    });

    test('kilitliyken yapay zekaya gönderilmez', () async {
      await planner.memory.add(DateTime(2026), 'Kızımın adı Elif');
      phone.isLocked = true;
      voice.script.add('selam');
      unawaited(talk.start());
      await pumpEventQueue();
      expect(provider.systems.single, isNot(contains('Elif')));
    });

    testWidgets('ayarlarda listelenir, onayla silinir', (tester) async {
      await planner.memory.add(DateTime(2026), 'Kızımın adı Elif');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MemorySection(memory: planner.memory)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Unut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(await planner.facts(), hasLength(1));
      await tester.tap(find.byTooltip('Unut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unut'));
      await tester.pumpAndSettle();
      expect(find.text('Henüz bir şey yok.'), findsOneWidget);
      expect(await planner.facts(), isEmpty);
    });
  });

  group('kafam karışık', () {
    const milk = ToolCall('listeye_ekle', {
      'liste': 'alisveris',
      'ogeler': ['süt'],
    });
    const bread = ToolCall('listeye_ekle', {
      'liste': 'alisveris',
      'ogeler': ['ekmek'],
    });
    Future<List<String>> noted() async => [
      for (final n in await planner.notes.all()) n.text,
    ];
    Future<List<String>> listed() async => [
      for (final i in await planner.lists.open()) i.text,
    ];
    Future<void> say(List<Object> script) async {
      voice.script.addAll(script);
      unawaited(talk.start());
      await pumpEventQueue(times: 200);
    }

    test('parçaları toplar, tek istekte ayırır, onayla kaydeder', () async {
      provider.calls.add([milk]);
      await say([
        'kafam karışık',
        'süt alacağım',
        silence,
        'başka da yok, bu kadar',
        'evet',
      ]);
      expect(provider.asked.single.map(textOf), [
        'süt alacağım. başka da yok,',
      ]);
      expect(voice.spoken, [
        'Anlat, dinliyorum. Bitince "bu kadar" de.',
        'Şunları çıkardım. Alışveriş listesine: süt. Kaydedeyim mi?',
        'Hepsini kaydettim. Artık aklında tutmana gerek yok.',
      ]);
      expect(await listed(), ['süt']);
      expect(await noted(), isEmpty);
      expect(talk.phase, TalkPhase.listening);
    });

    test('düzeltme yeniden sorulur, ilk öneri kaydedilmez', () async {
      provider.calls.addAll([
        [milk],
        [bread],
      ]);
      await say([
        'kafam karışık',
        'süt alacağım bu kadar',
        'süt değil ekmek',
        'evet',
      ]);
      expect(provider.asked.last.last, isA<UserSaid>());
      expect(textOf(provider.asked.last.last), 'süt değil ekmek');
      expect(await listed(), ['ekmek']);
    });

    test('hayır denirse hiçbir şey saklanmaz', () async {
      provider.calls.add([milk]);
      await say(['kafam karışık', 'süt alacağım bu kadar', 'hayır']);
      expect(voice.spoken.last, 'Tamam, hiçbirini kaydetmedim.');
      expect(await listed(), isEmpty);
      expect(await noted(), isEmpty);
    });

    test('anlatırken vazgeçilir', () async {
      await say(['kafam karışık', 'süt alacağım', 'vazgeç']);
      expect(provider.asked, isEmpty);
      expect(voice.spoken.last, 'Tamam, vazgeçtim.');
      expect(await noted(), isEmpty);
    });

    test('yapay zeka hata verirse anlatılan not olur', () async {
      provider.answer = () async => throw const ChatException('Hak doldu.');
      await say(['kafam karışık', 'süt alacağım bu kadar']);
      expect(
        talk.notice,
        'Hak doldu. Anlattıkların kaybolmasın diye not aldım.',
      );
      expect(await noted(), ['süt alacağım']);
    });

    test('dinleme bozulursa anlatılan not olur', () async {
      await say([
        'kafam karışık',
        'süt alacağım',
        const VoiceException('İnternet yok.'),
      ]);
      expect(talk.notice, contains('not aldım'));
      expect(await noted(), ['süt alacağım']);
    });

    test('cevap gelmezse anlatılan not olur', () async {
      provider.calls.add([milk]);
      await say([
        'kafam karışık',
        'süt alacağım bu kadar',
        silence,
        silence,
        silence,
      ]);
      expect(voice.spoken.last, contains('not aldım'));
      expect(await noted(), ['süt alacağım']);
      expect(await listed(), isEmpty);
    });

    test('uygulamadan çıkılırsa anlatılan not olur', () async {
      await say(['kafam karışık', 'süt alacağım']);
      await talk.stop();
      await pumpEventQueue();
      expect(await noted(), ['süt alacağım']);
    });

    test("anlatırken 112'yi ara çalışır", () async {
      await say(['kafam karışık', 'süt alacağım', "112'yi ara"]);
      expect(phone.done, ['çevir 112']);
      expect(provider.asked, isEmpty);
      expect(await noted(), ['süt alacağım']);
    });

    test('hatırlatma araya girer, anlatı sürer', () async {
      provider.calls.add([milk]);
      await say(['kafam karışık', 'süt alacağım']);
      voice.script.addAll(['tamam', 'bu kadar', 'evet']);
      phone.onReminder!(Reminder(7, DateTime(2026, 12, 31), 'ilaç'));
      await pumpEventQueue(times: 200);
      expect(phone.done, ['tamam 7']);
      expect(voice.spoken, contains('Sen devam et.'));
      expect(await listed(), ['süt']);
    });

    test('dertleşirse sohbet sürer', () async {
      provider.answer = () async => '[dert] Zor bir gün olmuş.';
      await say(['kafam karışık', 'çok yoruldum bu kadar', 'evet']);
      expect(voice.spoken[1], 'Zor bir gün olmuş.');
      expect(talk.feeling, Feeling.trouble);
      expect(provider.asked.last.map(textOf).first, 'çok yoruldum');
      expect(await noted(), isEmpty);
    });

    test('yapay zeka başlatırsa ilk söz de sayılır', () async {
      provider.calls.addAll([
        [const ToolCall('kafa_topla', {})],
        [milk],
      ]);
      await say(['kafam çok dolu süt alacağım', 'bu kadar', 'evet']);
      expect(provider.asked.last.map(textOf), ['kafam çok dolu süt alacağım']);
      expect(await listed(), ['süt']);
    });

    testWidgets('uzun susunca anlatı bitmiş sayılır', (tester) async {
      provider.calls.add([milk]);
      voice.script.addAll(['kafam karışık', 'süt alacağım']);
      unawaited(talk.start());
      await tester.pump();
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(talk.resting, isFalse);
      expect(talk.phase, TalkPhase.confirming);
      await talk.decide(true);
      await tester.pump();
      expect(await listed(), ['süt']);
      await talk.stop();
      await tester.pump(const Duration(seconds: 31));
    });
  });

  testWidgets('açılınca dinler, ayarlarda durur, anahtarla döner', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 560)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Yako hiç durmadığı için pumpAndSettle beklemesin.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    provider.answer = () async => 'çok uzun bir cevap ' * 30;
    voice.script.add('selam');
    final keys = FakeKeyStore();
    final wake = FakeWake();
    await tester.pumpWidget(
      MaterialApp(
        home: TalkScreen(
          controller: talk,
          keyStore: keys,
          wake: wake,
          backup: backup,
          lessons: lessons,
          model: FakeModel(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('selam'), findsOneWidget);
    expect(talk.phase, TalkPhase.listening);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Ayarlar'));
    await tester.pumpAndSettle();
    expect(talk.phase, TalkPhase.idle);
    await tester.enterText(find.byType(TextField), ' deneme-anahtar ');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(keys.key, 'deneme-anahtar');
    expect(find.text('Kayıtlı bir anahtar var.'), findsOneWidget);
    expect(find.text('deneme-anahtar'), findsNothing);

    // Dosya ekranından dönünce ayarlardayken dinlemeye başlamaz.
    files.onPick = () {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    };
    final save = find.text('Yedek al');
    await tester.scrollUntilVisible(
      save,
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(files.saved, contains('yako'));
    expect(files.saved, isNot(contains('deneme-anahtar')));
    expect(talk.phase, TalkPhase.idle);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(talk.phase, TalkPhase.listening);

    // Kütüphane açıkken dinlemez; arkadan dönünce de başlamaz.
    await tester.tap(find.text('Kütüphane'));
    await tester.pumpAndSettle();
    expect(find.textContaining('kullanma hakkın'), findsOneWidget);
    files.onPick!();
    await tester.pumpAndSettle();
    expect(talk.phase, TalkPhase.idle);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(talk.phase, TalkPhase.listening);

    // "Hey Yako" denirse Kütüphane kapanır, sohbet başlar.
    await tester.tap(find.text('Kütüphane'));
    await tester.pumpAndSettle();
    wake.onWoken!();
    await tester.pumpAndSettle();
    expect(find.textContaining('kullanma hakkın'), findsNothing);
    expect(talk.phase, TalkPhase.listening);

    // Arka plana geçince mikrofon bırakılır, dönünce yeniden dinlenir.
    for (final (state, phase) in [
      (AppLifecycleState.inactive, TalkPhase.listening),
      (AppLifecycleState.hidden, TalkPhase.idle),
      (AppLifecycleState.inactive, TalkPhase.listening),
      (AppLifecycleState.resumed, TalkPhase.listening),
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
      expect(talk.phase, phase, reason: "$state: ${talk.notice}");
    }
    await talk.stop();
  });

  Future<void> openWake(WidgetTester tester, FakeWake wake) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: WakeSection(wake: wake)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester) =>
      tester.widget<Switch>(find.byType(Switch)).value;

  testWidgets('Hey Yako açılınca eksik izni anlatır', (tester) async {
    await openWake(tester, FakeWake());
    expect(isOn(tester), isTrue);

    await tester.tap(find.text('İzin ekranını aç'));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.text('İzin ekranını aç'), findsNothing);
    expect(isOn(tester), isTrue);
  });

  testWidgets('asistan seçilince yan tuş hazır görünür', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: WakeSection(wake: FakeWake())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asistan ayarını aç'));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Hazır'), findsOneWidget);
    expect(find.text('Asistan ayarını aç'), findsNothing);
  });

  testWidgets('mikrofon izni verilmezse Hey Yako kapalı kalır', (tester) async {
    await openWake(tester, FakeWake()..allowMic = false);
    expect(isOn(tester), isFalse);
    expect(find.textContaining('mikrofon izni gerekiyor'), findsOneWidget);
  });
}
