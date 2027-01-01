import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yako/lesson/lesson.dart';
import 'package:yako/lesson/lesson_store.dart';
import 'package:yako/library/files.dart';
import 'package:yako/library/language.dart';
import 'package:yako/library/library.dart';
import 'package:yako/library/library_screen.dart';
import 'package:yako/library/text.dart';
import 'package:yako/lists/lists.dart';
import 'package:yako/notes/notes.dart';
import 'package:yako/tasks/phone.dart';
import 'package:yako/tasks/task_planner.dart';

import 'fake_folder.dart';
import 'fake_phone.dart';
import 'fake_store.dart';
import 'fake_voice.dart';

Uint8List bytes(String text) => utf8.encode(text);

String cue(int n, String from, String to, String text) =>
    '$n\n00:00:$from --> 00:00:$to\n$text\n\n';

void main() {
  const en = Language.english;

  group('harf kodlaması', () {
    test('UTF-8, işaretli UTF-8 ve UTF-16', () {
      const text = 'Café “ok” привет';
      String read(List<int> b) => decodeText(b, latin1252);
      List<int> wide(bool little) => [
        for (final c in text.codeUnits)
          ...little ? [c & 255, c >> 8] : [c >> 8, c & 255],
      ];
      expect(read(bytes(text)), text);
      expect(read([0xEF, 0xBB, 0xBF, ...bytes(text)]), text);
      expect(read([0xFF, 0xFE, ...wide(true)]), text);
      expect(read([0xFE, 0xFF, ...wide(false)]), text);
      expect(
        read([
          for (final c in 'plain text'.codeUnits) ...[c, 0],
        ]),
        'plain text',
      );
    });

    test('eski Windows ve KOI8-R', () {
      expect(
        decodeText([0x93, 0x43, 0x61, 0x66, 0xE9, 0x94, 0x92], latin1252),
        '“Café”’',
      );
      expect(
        decodeText([0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2, 0xB8], cyrillic),
        'Приветё',
      );
      expect(
        decodeText([0xF0, 0xD2, 0xC9, 0xD7, 0xC5, 0xD4, 0xA3], cyrillic),
        'Приветё',
      );
    });

    test('tek bozuk bayt UTF-8 dosyayı bozmaz', () {
      final text = 'straße über schön ' * 4;
      expect(
        decodeText([...bytes(text), 0xFF], latin1252),
        startsWith('straße über'),
      );
    });
  });

  group('altyazı', () {
    List<String> texts(String srt) => [for (final s in parseSrt(srt)) s.text];

    test('satırlara yayılan cümle birleşir, aynı satırdakiler ayrılır', () {
      final found = parseSrt(
        cue(1, '01,000', '02,000', 'I was walking') +
            cue(2, '02,100', '04,100', 'down the street. Then it rained.'),
      );
      expect(
        [for (final s in found) s.text],
        ['I was walking down the street.', 'Then it rained.'],
      );
      expect(found[0].from, 1000);
      expect(found[0].to, inInclusiveRange(2900, 3300));
      expect(found[1].from, inInclusiveRange(3000, 3300));
      expect(found[1].to, inInclusiveRange(4000, 4200));
    });

    test('biçim, açıklama ve konuşan adı atılır; kişiler karışmaz', () {
      expect(
        texts(
          cue(1, '01,000', '02,000', '<i>Hello there</i>\r\n[door opens]') +
              cue(
                2,
                '02,100',
                '03,000',
                '- JOHN: Is that you?\n- Yes, Mr. Lee.',
              ) +
              cue(3, '03,100', '04,000', '♪ ♪') +
              cue(4, '04,100', '05,000', '{\\an8}(laughs) Good.'),
        ),
        ['Hello there', 'Is that you?', 'Yes, Mr. Lee.', 'Good.'],
      );
    });

    test('noktasız uzun altyazı satır başlarından bölünür', () {
      final found = texts(
        [
          for (var i = 1; i < 7; i++)
            cue(i, '0$i,000', '0$i,900', 'these are five plain words'),
        ].join(),
      );
      expect(found, hasLength(3));
      expect(found.first.split(' '), hasLength(10));
    });

    test('altyazı olmayan boş gelir', () {
      expect(parseSrt('merhaba dünya'), isEmpty);
      expect(parseSrt(''), isEmpty);
      expect(texts(cue(1, '05,000', '04,000', 'ters zaman')), isEmpty);
    });

    test('düz yazı cümlelere ayrılır', () {
      expect(
        [
          for (final s in parsePlain('# Title\n- One. Two!\n\n1) Three?'))
            s.text,
        ],
        ['Title', 'One.', 'Two!', 'Three?'],
      );
    });
  });

  group('kütüphane', () {
    late FakeFolder folder;
    late FakeStore store;
    late Library library;
    late Lessons lessons;
    const at = 'ingilizce/materyal/';
    final srt = bytes(cue(1, '01,000', '02,000', 'Hello there.'));

    setUp(() {
      folder = FakeFolder();
      store = FakeStore();
      library = Library(folder, store);
      lessons = Lessons(
        voice: FakeVoice(),
        planner: TaskPlanner(
          FakePhone(),
          notes: Notes(store),
          lists: Lists(store),
          memory: Notes.memory(store),
        ),
        store: LessonStore(store),
        library: library,
      );
    });

    Future<Map<String, FileState>> states([
      Shelf shelf = Shelf.material,
    ]) async => {
      for (final i in (await library.scan(en))[shelf]!) i.name: i.state,
    };

    test('her dosyanın durumu', () async {
      folder.files.addAll({
        '${at}film.mp4': srt,
        '${at}film.en.srt': srt,
        '${at}yalniz.srt': srt,
        '${at}sarki.mp3': srt,
        '${at}bozuk.srt': bytes('bu altyazı değil'),
        '${at}bos.mp3': Uint8List(0),
        '${at}kitap.pdf': srt,
        '${at}yazi.txt': bytes('One. Two.'),
        '${at}tuhaf.xyz': srt,
        '${at}linkler.txt': bytes(
          'yalniz | https://youtu.be/a\nhttps://youtu.be/b\nbu link değil\n',
        ),
        'ingilizce/yontem/golgeleme.md': bytes('Dinle, tekrar et.'),
        'ingilizce/yontem/film.mp4': srt,
      });
      expect(await states(), {
        'bos.mp3': FileState.unreadable,
        'bozuk.srt': FileState.unreadable,
        'film.en.srt': FileState.ready,
        'film.mp4': FileState.ready,
        'kitap.pdf': FileState.phrases,
        'sarki.mp3': FileState.noSubtitle,
        'tuhaf.xyz': FileState.unreadable,
        'yalniz.srt': FileState.noVideo,
        'yazi.txt': FileState.ready,
        'yalniz': FileState.ready,
        'https://youtu.be/b': FileState.noSubtitle,
      });
      expect(await states(Shelf.method), {
        'film.mp4': FileState.unreadable,
        'golgeleme.md': FileState.ready,
      });
    });

    test('değişmeyen dosya yeniden okunmaz', () async {
      folder.files['${at}a.srt'] = srt;
      await library.scan(en);
      await library.scan(Language.german);
      await Library(folder, store).scan(en);
      expect(folder.reads, ['a.srt']);
      folder.files['${at}a.srt'] = bytes('bozuldu');
      expect((await states())['a.srt'], FileState.unreadable);
      expect(folder.reads, hasLength(2));
    });

    test('link eklenir, çoğalmaz, silinir; diğer satırlar kalır', () async {
      folder.files['${at}linkler.txt'] = bytes('benim notum');
      await library.addLink(en, 'film|1', ' https://youtu.be/x ');
      expect(
        utf8.decode(folder.files['${at}linkler.txt']!),
        'benim notum\nfilm 1 | https://youtu.be/x\n',
      );
      await expectLater(
        library.addLink(en, '', 'https://youtu.be/x'),
        throwsA(isA<TaskException>()),
      );
      for (final bad in ['youtube', 'javascript:alert(1)', 'file:///a', '']) {
        await expectLater(
          library.addLink(en, 'a', bad),
          throwsA(isA<TaskException>()),
        );
      }
      final item = (await library.scan(en))[Shelf.material]!.single;
      await library.delete(en, Shelf.material, item);
      expect(utf8.decode(folder.files['${at}linkler.txt']!), 'benim notum\n');
    });

    Future<void> open(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(360, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: LibraryScreen(lessons: lessons)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('ilk açılışta klasör seçtirir', (tester) async {
      folder.chosen = false;
      await open(tester);
      expect(find.text('Dosya ekle'), findsNothing);
      await tester.tap(find.text('Klasörü seç'));
      await tester.pumpAndSettle();
      expect(find.text('Dosya ekle'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('üzerine yazmadan ve silmeden önce sorar', (tester) async {
      folder
        ..files['${at}a.srt'] = srt
        ..sources = {'u1': bytes('yeni'), 'u2': srt}
        ..picks = const [
          Picked('u1', 'a.srt'),
          Picked('u2', 'b.srt'),
          Picked('u2', 'c.exe'),
        ];
      await open(tester);
      await tester.tap(find.text('Dosya ekle').first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('eski dosya silinir'), findsOneWidget);
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(folder.files['${at}a.srt'], srt);
      expect(folder.files, contains('${at}b.srt'));
      expect(folder.files, isNot(contains('${at}c.exe')));
      expect(find.textContaining('c.exe'), findsOneWidget);

      await tester.tap(find.byTooltip('Sil').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('telefonundaki klasörden de'), findsOneWidget);
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(folder.files, contains('${at}a.srt'));
      await tester.tap(find.byTooltip('Sil').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sil'));
      await tester.pumpAndSettle();
      expect(folder.files, isNot(contains('${at}a.srt')));
      expect(tester.takeException(), isNull);
    });
  });
}
