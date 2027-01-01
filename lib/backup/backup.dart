import 'dart:convert';

import 'package:flutter/services.dart';

import '../lists/lists.dart';
import '../notes/notes.dart';
import '../tasks/phone.dart';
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
    required this.files,
    this.now = DateTime.now,
  });

  static const _version = 1;

  final PhoneActions phone;
  final Notes notes;
  final Lists lists;
  final UserFiles files;
  final DateTime Function() now;

  /// Dosya ekranı Yako'nun önüne geçti; geri dönünce sohbet başlamasın.
  bool picking = false;

  /// Kullanıcıya söylenecek sonuç; vazgeçtiyse null.
  Future<String?> save() => _guard(() async {
    final reminders = await phone.reminders();
    final allNotes = await notes.all();
    final open = await lists.open();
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
              {'zaman': r.at.toUtc().toIso8601String(), 'metin': r.text},
          ],
          'notlar': [
            for (final n in allNotes)
              {'zaman': n.at.toUtc().toIso8601String(), 'metin': n.text},
          ],
          'listeler': [
            for (final i in open) {'liste': i.kind.id, 'metin': i.text},
          ],
        }),
      ),
    );
    return saved
        ? 'Yedek kaydedildi: ${reminders.length} hatırlatma, '
              '${allNotes.length} not, ${open.length} liste maddesi.'
        : null;
  });

  /// Yedektekileri telefondakilere ekler; telefondaki hiçbir şeyi silmez.
  Future<String?> restore() => _guard(() async {
    final text = await _pick(files.open);
    if (text == null) return null;
    final json = _read(text);
    // Hepsi denetlenmeden hiçbir şey eklenmez.
    final wanted = _items(json['hatirlatmalar']);
    // Eski sürümlerin yedeğinde bu bölümler yok.
    final wantedNotes = _items(json['notlar'] ?? const <Object?>[]);
    final wantedItems = _listItems(json['listeler'] ?? const <Object?>[]);

    final known = {for (final r in await phone.reminders()) (r.at, r.text)};
    final fresh = <_Item>[];
    final late = <_Item>[];
    for (final item in wanted) {
      if (!known.add(item)) continue;
      (item.$1.isAfter(now()) ? fresh : late).add(item);
    }
    final knownNotes = {for (final n in await notes.all()) (n.at, n.text)};
    final freshNotes = wantedNotes.where(knownNotes.add).toList();
    if (fresh.isNotEmpty && !await phone.allow(Permit.notify)) {
      throw const TaskException(
        'Hatırlatmaları geri yükleyebilmem için bildirim izni gerekiyor.',
      );
    }
    if (freshNotes.isNotEmpty) await notes.addAll(freshNotes);
    final freshItems = await lists.add(wantedItems);
    for (final (at, text) in fresh) {
      await phone.remind(at, text);
    }
    return [
      fresh.isEmpty && freshNotes.isEmpty && freshItems.isEmpty
          ? 'Yedekte eklenecek yeni bir şey yok.'
          : '${joinWords([if (fresh.isNotEmpty) '${fresh.length} hatırlatma', if (freshNotes.isNotEmpty) '${freshNotes.length} not', if (freshItems.isNotEmpty) '${freshItems.length} liste maddesi'])} geri yüklendi.',
      if (late.isNotEmpty)
        'Zamanı geçtiği için eklenmeyen: '
            '${late.map((i) => '${i.$2} (${describeTime(i.$1, now())})').join(', ')}.',
    ].join(' ');
  });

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
