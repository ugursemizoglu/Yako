import 'dart:convert';

import 'package:flutter/services.dart';

import '../tasks/phone.dart';
import '../tasks/turkish.dart';
import 'files.dart';

/// Yako'nun telefonda tuttuklarını tek bir JSON dosyasına yazar ve geri alır.
/// Gemini anahtarı ve "ogrenme" klasörü yedeğe girmez.
class Backup {
  Backup({required this.phone, required this.files, this.now = DateTime.now});

  static const _version = 1;

  final PhoneActions phone;
  final UserFiles files;
  final DateTime Function() now;

  /// Dosya ekranı Yako'nun önüne geçti; geri dönünce sohbet başlamasın.
  bool picking = false;

  /// Kullanıcıya söylenecek sonuç; vazgeçtiyse null.
  Future<String?> save() => _guard(() async {
    final reminders = await phone.reminders();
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
        }),
      ),
    );
    return saved ? 'Yedek kaydedildi: ${reminders.length} hatırlatma.' : null;
  });

  /// Yedektekileri telefondakilere ekler; telefondaki hiçbir şeyi silmez.
  Future<String?> restore() => _guard(() async {
    final text = await _pick(files.open);
    if (text == null) return null;
    final wanted = _read(text);

    String key(Reminder r) => '${r.at.millisecondsSinceEpoch} ${r.text}';
    final known = {for (final r in await phone.reminders()) key(r)};
    final fresh = <Reminder>[];
    final late = <Reminder>[];
    for (final r in wanted) {
      if (!known.add(key(r))) continue;
      (r.at.isAfter(now()) ? fresh : late).add(r);
    }
    if (fresh.isNotEmpty && !await phone.allow(Permit.notify)) {
      throw const TaskException(
        'Hatırlatmaları geri yükleyebilmem için bildirim izni gerekiyor.',
      );
    }
    for (final r in fresh) {
      await phone.remind(r.at, r.text);
    }
    return [
      fresh.isEmpty
          ? 'Yedekte eklenecek yeni bir hatırlatma yok.'
          : '${fresh.length} hatırlatma geri yüklendi.',
      if (late.isNotEmpty)
        'Zamanı geçtiği için eklenmeyen: '
            '${late.map((r) => '${r.text} (${describeTime(r.at, now())})').join(', ')}.',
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
  static List<Reminder> _read(String text) {
    const broken = TaskException('Bu dosya bir Yako yedeği değil ya da bozuk.');
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw broken;
    }
    if (json case {'uygulama': 'yako', 'surum': final int version}) {
      if (version > _version) {
        throw const TaskException(
          'Bu yedek daha yeni bir Yako ile alınmış. Önce uygulamayı güncelle.',
        );
      }
    } else {
      throw broken;
    }
    final items = json['hatirlatmalar'];
    if (items is! List) throw broken;
    return [
      for (final item in items)
        if (item case {'zaman': final String time, 'metin': final String text})
          Reminder(
            0,
            (DateTime.tryParse(time) ?? (throw broken)).toLocal(),
            text.trim().isEmpty ? throw broken : text,
          )
        else
          throw broken,
    ];
  }
}
