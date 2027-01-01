import 'dart:convert';

import 'package:flutter/services.dart';

import '../lesson/lesson_store.dart';
import '../library/language.dart';
import '../lists/lists.dart';
import '../notes/notes.dart';
import '../tasks/phone.dart';
import '../tasks/repeat.dart';
import '../tasks/turkish.dart';
import 'files.dart';

typedef _Item = (DateTime at, String text);

const _broken = TaskException('Bu dosya bir Yako yedeği değil ya da bozuk.');

/// Yako'nun telefonda tuttuklarını tek bir JSON dosyasına yazar ve geri alır.
/// Gemini anahtarı ve "ogrenme" klasörü yedeğe girmez.
class Backup {
  Backup({
    required this.phone,
    required this.notes,
    required this.lists,
    required this.memory,
    required this.words,
    required this.files,
    this.now = DateTime.now,
  });

  static const _version = 1;

  final PhoneActions phone;
  final Notes notes;
  final Lists lists;
  final Notes memory;
  final LessonStore words;
  final UserFiles files;
  final DateTime Function() now;

  /// Dosya ekranı Yako'nun önüne geçti; geri dönünce sohbet başlamasın.
  bool picking = false;

  /// Kullanıcıya söylenecek sonuç; vazgeçtiyse null.
  Future<String?> save() => _guard(() async {
    final reminders = await phone.reminders();
    final allNotes = await notes.all();
    final open = await lists.open();
    final facts = await memory.all();
    final studied = await words.words();
    final summaries = await words.summaries();
    final t = now();
    String two(int n) => n.toString().padLeft(2, '0');
    final saved = await _pick(
      () => files.save(
        'yako-yedek-${t.year}-${two(t.month)}-${two(t.day)}.json',
        const JsonEncoder.withIndent('  ').convert({
          'uygulama': 'yako',
          'surum': _version,
          'tarih': t.toUtc().toIso8601String(),
          'hatirlatmalar': [
            for (final r in reminders)
              {
                'zaman': r.at.toUtc().toIso8601String(),
                'metin': r.text,
                'yineleme': ?r.repeat?.spec,
                'ders': ?r.study,
              },
          ],
          'notlar': _texts(allNotes),
          'hafiza': _texts(facts),
          // Cümlesi ders dosyasından geldiği için yazılmaz.
          'kelimeler': [
            for (final w in studied)
              {
                'dil': w.language.id,
                'kelime': w.word,
                'kutu': w.box,
                'zaman': w.due.toUtc().toIso8601String(),
              },
          ],
          'ders_ozetleri': [
            for (final s in summaries)
              {
                'zaman': s.at.toUtc().toIso8601String(),
                'dil': s.language.id,
                'cumleler': [
                  for (final (text, meaning) in s.lines) [text, meaning],
                ],
              },
          ],
          'listeler': [
            for (final i in open) {'liste': i.kind.id, 'metin': i.text},
          ],
        }),
      ),
    );
    return saved
        ? 'Yedek kaydedildi: ${reminders.length} hatırlatma, '
              '${allNotes.length} not, ${open.length} liste maddesi, '
              '${facts.length} hafıza bilgisi, ${studied.length} kelime'
              '${summaries.isEmpty ? '' : ', ${summaries.length} ders özeti'}.'
        : null;
  });

  static List<Map<String, String>> _texts(List<Note> notes) => [
    for (final n in notes)
      {'zaman': n.at.toUtc().toIso8601String(), 'metin': n.text},
  ];

  /// [wanted] içinden [notes] dosyasında olmayanlar.
  static Future<List<_Item>> _missing(Notes notes, List<_Item> wanted) async {
    final known = {for (final n in await notes.all()) (n.at, n.text)};
    return wanted.where(known.add).toList();
  }

  /// Yedektekileri telefondakilere ekler; telefondaki hiçbir şeyi silmez.
  Future<String?> restore() => _guard(() async {
    final text = await _pick(files.open);
    if (text == null) return null;
    final json = _read(text);
    // Hepsi denetlenmeden hiçbir şey eklenmez.
    final wanted = _reminders(json['hatirlatmalar']);
    // Eski sürümlerin yedeğinde bu bölümler yok.
    final wantedNotes = _items(json['notlar'] ?? const <Object?>[]);
    final wantedFacts = _items(json['hafiza'] ?? const <Object?>[]);
    final wantedWords = _words(json['kelimeler'] ?? const <Object?>[]);
    final wantedSummaries = _summaries(
      json['ders_ozetleri'] ?? const <Object?>[],
    );
    final wantedItems = _listItems(json['listeler'] ?? const <Object?>[]);

    final known = {for (final r in await phone.reminders()) _key(r)};
    final fresh = <Reminder>[];
    final late = <Reminder>[];
    for (final r in wanted) {
      if (!known.add(_key(r))) continue;
      // Yinelenenin zamanı geçmez; telefon sıradaki seferi bulur.
      (r.repeat != null || r.at.isAfter(now()) ? fresh : late).add(r);
    }
    final freshNotes = await _missing(notes, wantedNotes);
    final freshFacts = await _missing(memory, wantedFacts);
    if (fresh.isNotEmpty && !await phone.allow(Permit.notify)) {
      throw const TaskException(
        'Hatırlatmaları geri yükleyebilmem için bildirim izni gerekiyor.',
      );
    }
    if (freshNotes.isNotEmpty) await notes.addAll(freshNotes);
    if (freshFacts.isNotEmpty) await memory.addAll(freshFacts);
    final freshItems = await lists.add(wantedItems);
    final freshWords = await words.addMissing(wantedWords);
    final freshSummaries = await words.addSummaries(wantedSummaries);
    for (final r in fresh) {
      await phone.remind(r.at, r.text, repeat: r.repeat, study: r.study);
    }
    final added = [
      for (final (count, name) in [
        (fresh.length, 'hatırlatma'),
        (freshNotes.length, 'not'),
        (freshItems.length, 'liste maddesi'),
        (freshFacts.length, 'hafıza bilgisi'),
        (freshWords, 'kelime'),
        (freshSummaries, 'ders özeti'),
      ])
        if (count > 0) '$count $name',
    ];
    return [
      added.isEmpty
          ? 'Yedekte eklenecek yeni bir şey yok.'
          : '${joinWords(added)} geri yüklendi.',
      if (late.isNotEmpty)
        'Zamanı geçtiği için eklenmeyen: '
            '${late.map((r) => '${r.text} (${describeTime(r.at, now())})').join(', ')}.',
    ].join(' ');
  });

  /// Yinelenen her seferinde ilerler; aynı olduğu saatinden anlaşılır.
  static Object _key(Reminder r) => switch (r.repeat) {
    null => (r.at, r.text),
    final repeat => (r.text, repeat.describe(r.at)),
  };

  Future<T> _pick<T>(Future<T> Function() open) async {
    picking = true;
    try {
      return await open();
    } on PlatformException {
      picking = false;
      rethrow;
    }
  }

  Future<String?> _guard(Future<String?> Function() work) async {
    try {
      return await work();
    } on TaskException catch (e) {
      return e.message;
    } on PlatformException catch (e) {
      return switch (e.code) {
        'no_app' => 'Telefonunda dosya seçme ekranı bulamadım.',
        'too_big' => 'Bu dosya bir Yako yedeği olamayacak kadar büyük.',
        _ => 'Dosyaya ulaşamadım. Başka bir yer seçip dener misin?',
      };
    }
  }

  /// Dosya elle değiştirilmiş veya başka bir dosya olabilir; her şey denetlenir.
  static Map<dynamic, dynamic> _read(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw _broken;
    }
    if (json case {'uygulama': 'yako', 'surum': final int version}) {
      if (version > _version) {
        throw const TaskException(
          'Bu yedek daha yeni bir Yako ile alınmış. Önce uygulamayı güncelle.',
        );
      }
    } else {
      throw _broken;
    }
    return json;
  }

  static List<Reminder> _reminders(Object? items) {
    final times = _items(items);
    return [
      for (final (i, item) in (items! as List<dynamic>).indexed)
        Reminder(
          0,
          times[i].$1,
          times[i].$2,
          repeat: switch ((item as Map<dynamic, dynamic>)['yineleme']) {
            null => null,
            final String spec => Repeat.parse(spec) ?? (throw _broken),
            _ => throw _broken,
          },
          study: switch (item['ders']) {
            null => null,
            final id => Language.of(id)?.id ?? (throw _broken),
          },
        ),
    ];
  }

  static List<ListItem> _listItems(Object? items) {
    if (items is! List) throw _broken;
    return [
      for (final item in items)
        if (item case {'liste': final String list, 'metin': final String text})
          ListItem(
            ListKind.of(list) ?? (throw _broken),
            text.trim().isEmpty ? throw _broken : text,
          )
        else
          throw _broken,
    ];
  }

  static List<StudyWord> _words(Object? items) {
    if (items is! List) throw _broken;
    return [
      for (final item in items)
        if (item
            case {
              'dil': final String language,
              'kelime': final String word,
              'kutu': final int box,
              'zaman': final String time,
            }
            when box >= 0 && box < LessonStore.days.length)
          StudyWord(
            Language.of(language) ?? (throw _broken),
            word.trim().isEmpty ? throw _broken : word,
            word,
            box,
            (DateTime.tryParse(time) ?? (throw _broken)).toLocal(),
          )
        else
          throw _broken,
    ];
  }

  static List<LessonSummary> _summaries(Object? items) {
    if (items is! List) throw _broken;
    return [
      for (final item in items)
        if (item case {
          'zaman': final String time,
          'dil': final String language,
          'cumleler': final List<dynamic> lines,
        })
          LessonSummary(
            (DateTime.tryParse(time) ?? (throw _broken)).toLocal(),
            Language.of(language) ?? (throw _broken),
            [
              for (final l in lines)
                if (l case [final String text, final String meaning])
                  (text, meaning)
                else
                  throw _broken,
            ],
          )
        else
          throw _broken,
    ];
  }

  static List<_Item> _items(Object? items) {
    if (items is! List) throw _broken;
    return [
      for (final item in items)
        if (item case {'zaman': final String time, 'metin': final String text})
          (
            (DateTime.tryParse(time) ?? (throw _broken)).toLocal(),
            text.trim().isEmpty ? throw _broken : text,
          )
        else
          throw _broken,
    ];
  }
}
