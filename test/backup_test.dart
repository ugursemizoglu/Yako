import 'package:flutter_test/flutter_test.dart';
import 'package:yako/backup/backup.dart';
import 'package:yako/tasks/phone.dart';

import 'fake_files.dart';
import 'fake_phone.dart';

void main() {
  late FakePhone phone;
  late FakeFiles files;
  late Backup backup;
  var now = DateTime(2027, 1, 1, 12);

  setUp(() {
    now = DateTime(2027, 1, 1, 12);
    phone = FakePhone();
    files = FakeFiles();
    backup = Backup(phone: phone, files: files, now: () => now);
  });

  test('yedek alınır ve başka telefona yüklenir', () async {
    phone.waiting = [
      Reminder(4, DateTime(2027, 1, 1, 18), 'Çay "demle"\nve iç'),
      Reminder(5, DateTime(2027, 1, 3, 9), 'İlaç'),
    ];
    expect(await backup.save(), 'Yedek kaydedildi: 2 hatırlatma.');
    expect(files.name, 'yako-yedek-2027-01-01.json');

    phone.waiting = [];
    now = DateTime(2027, 1, 2, 12);
    expect(
      await backup.restore(),
      '1 hatırlatma geri yüklendi. Zamanı geçtiği için eklenmeyen: '
      'Çay "demle"\nve iç (1 Ocak Cuma 18:00).',
    );
    expect(phone.done, ['hatırlat 2027-01-03 09:00:00.000 İlaç']);
  });

  test('aynı yedek ikinci kez yüklenince çoğalmaz', () async {
    phone.waiting = [Reminder(4, DateTime(2027, 1, 1, 18), 'su')];
    await backup.save();
    expect(await backup.restore(), contains('yeni bir hatırlatma yok'));
    expect(phone.done, isEmpty);
  });

  test('vazgeçilirse bir şey denmez', () async {
    files.saved = null;
    expect(await backup.save(), isNull);
    expect(await backup.restore(), isNull);
  });

  test('bildirim izni yoksa eklenmez', () async {
    phone.waiting = [Reminder(4, DateTime(2027, 1, 1, 18), 'su')];
    await backup.save();
    phone
      ..waiting = []
      ..denied.add(Permit.notify);
    expect(await backup.restore(), contains('bildirim izni'));
    expect(phone.done, isEmpty);
  });

  for (final (name, text, message) in [
    ('boş', '', 'bozuk'),
    ('başka dosya', '{"a": 1}', 'bozuk'),
    ('liste', '[1]', 'bozuk'),
    ('eksik liste', '{"uygulama":"yako","surum":1}', 'bozuk'),
    (
      'bozuk zaman',
      '{"uygulama":"yako","surum":1,"hatirlatmalar":'
          '[{"zaman":"2030-01-01T00:00:00Z","metin":"a"},'
          '{"zaman":"yarın","metin":"b"}]}',
      'bozuk',
    ),
    (
      'yeni sürüm',
      '{"uygulama":"yako","surum":2,"hatirlatmalar":[]}',
      'daha yeni',
    ),
  ]) {
    test('$name dosya reddedilir, hiçbir şey eklenmez', () async {
      files.saved = text;
      expect(await backup.restore(), contains(message));
      expect(phone.done, isEmpty);
    });
  }
}
