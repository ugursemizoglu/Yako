import 'package:flutter_test/flutter_test.dart';
import 'package:yako/backup/backup.dart';
import 'package:yako/lesson/lesson_store.dart';
import 'package:yako/library/language.dart';
import 'package:yako/lists/lists.dart';
import 'package:yako/notes/notes.dart';
import 'package:yako/tasks/phone.dart';
import 'package:yako/tasks/repeat.dart';

import 'fake_files.dart';
import 'fake_phone.dart';
import 'fake_store.dart';

void main() {
  late FakePhone phone;
  late FakeFiles files;
  late Backup backup;
  late Notes notes;
  late Lists lists;
  late Notes memory;
  late LessonStore words;
  var now = DateTime(2027, 1, 1, 12);

  setUp(() {
    now = DateTime(2027, 1, 1, 12);
    phone = FakePhone();
    files = FakeFiles();
    notes = Notes(FakeStore());
    lists = Lists(FakeStore());
    memory = Notes.memory(FakeStore());
    words = LessonStore(FakeStore());
    backup = Backup(
      phone: phone,
      notes: notes,
      lists: lists,
      memory: memory,
      words: words,
      files: files,
      now: () => now,
    );
  });

  test('yedek alınır ve başka telefona yüklenir', () async {
    phone.waiting = [
      Reminder(4, DateTime(2027, 1, 1, 18), 'Çay "demle"\nve iç'),
      Reminder(5, DateTime(2027, 1, 3, 9), 'İlaç'),
    ];
    expect(
      await backup.save(),
      'Yedek kaydedildi: 2 hatırlatma, 0 not, 0 liste maddesi, '
      '0 hafıza bilgisi, 0 kelime.',
    );
    expect(files.name, 'yako-yedek-2027-01-01.json');

    phone.waiting = [];
    now = DateTime(2027, 1, 2, 12);
    expect(
      await backup.restore(),
      '1 hatırlatma geri yüklendi. Zamanı geçtiği için eklenmeyen: '
      'Çay "demle"\nve iç (dün 18:00).',
    );
    expect(phone.done, ['hatırlat 2027-01-03 09:00:00.000 İlaç']);
  });

  test('aynı yedek ikinci kez yüklenince çoğalmaz', () async {
    phone.waiting = [Reminder(4, DateTime(2027, 1, 1, 18), 'su')];
    await backup.save();
    expect(await backup.restore(), contains('yeni bir şey yok'));
    expect(phone.done, isEmpty);
  });

  test('notlar yedeğe girer, çoğalmadan geri gelir', () async {
    await notes.add(DateTime(2026, 12, 30, 9, 15, 3, 7), 'Anahtar çekmecede');
    await notes.add(now, 'Süt bitti');
    await backup.save();
    await notes.remove(1);
    expect(await backup.restore(), '1 not geri yüklendi.');
    expect((await notes.all()).map((n) => n.text), [
      'Anahtar çekmecede',
      'Süt bitti',
    ]);
    expect(await backup.restore(), contains('yeni bir şey yok'));
  });

  test('yinelenen, zamanı geçse de geri gelir ve çoğalmaz', () async {
    const daily = Repeat.daily();
    phone.waiting = [
      Reminder(1, DateTime(2027, 1, 1, 9), 'ilaç', repeat: daily),
    ];
    await backup.save();
    phone.waiting = [
      Reminder(1, DateTime(2027, 1, 5, 9), 'ilaç', repeat: daily),
    ];
    expect(await backup.restore(), contains('yeni bir şey yok'));
    phone.waiting = [];
    now = DateTime(2027, 2, 1);
    expect(await backup.restore(), '1 hatırlatma geri yüklendi.');
    expect(phone.done, ['hatırlat 2027-01-01 09:00:00.000 ilaç D']);
  });

  test('ders teklifi ve sohbet özetleri yedeğe girer', () async {
    phone.waiting = [
      Reminder(
        1,
        DateTime(2027, 1, 1, 20),
        'İngilizce dersi',
        repeat: const Repeat.daily(),
        study: 'ingilizce',
      ),
    ];
    final summary = LessonSummary(now, Language.english, const [
      ('I like tea.', 'Çayı severim.'),
    ]);
    await words.addSummaries([summary]);
    expect(await backup.save(), endsWith('0 kelime, 1 ders özeti.'));
    expect(await backup.restore(), contains('yeni bir şey yok'));
    phone.waiting = [];
    await words.removeSummary(summary);
    expect(
      await backup.restore(),
      '1 hatırlatma ve 1 ders özeti geri yüklendi.',
    );
    expect(phone.done.single, endsWith('İngilizce dersi D ders:ingilizce'));
    expect((await words.summaries()).single.lines, summary.lines);
  });

  test('listelerde duranlar yedeğe girer', () async {
    await lists.add(const [
      ListItem(ListKind.shopping, 'süt'),
      ListItem(ListKind.todo, 'fatura'),
      ListItem(ListKind.shopping, 'ekmek'),
    ]);
    await backup.save();
    await lists.remove(await lists.open(ListKind.shopping));
    expect(await backup.restore(), '2 liste maddesi geri yüklendi.');
    expect(await lists.open(), hasLength(3));
  });

  test('hafıza yedeğe girer, notlara karışmaz', () async {
    await memory.add(now, 'Kızımın adı Elif');
    await backup.save();
    await memory.clear();
    expect(await backup.restore(), '1 hafıza bilgisi geri yüklendi.');
    expect((await memory.all()).single.text, 'Kızımın adı Elif');
    expect(await notes.all(), isEmpty);
    expect(await backup.restore(), contains('yeni bir şey yok'));
  });

  test('kelimeler yedeğe cümlesiz girer', () async {
    await words.learn(Language.english, 'Though', 'Secret line though.', now);
    await backup.save();
    expect(files.saved, isNot(contains('Secret')));
    await words.forget(Language.english, 'though');
    expect(await backup.restore(), '1 kelime geri yüklendi.');
    expect((await words.words()).single.word, 'though');
    expect(await backup.restore(), contains('yeni bir şey yok'));
  });

  test('notlardan önceki yedek de açılır', () async {
    files.saved =
        '{"uygulama":"yako","surum":1,"hatirlatmalar":'
        '[{"zaman":"2030-01-01T00:00:00Z","metin":"a"}]}';
    expect(await backup.restore(), '1 hatırlatma geri yüklendi.');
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
      'bozuk yineleme',
      '{"uygulama":"yako","surum":1,"hatirlatmalar":'
          '[{"zaman":"2030-01-01T00:00:00Z","metin":"a","yineleme":"H:1:0:23"}]}',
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
