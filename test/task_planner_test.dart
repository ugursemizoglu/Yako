import 'package:flutter_test/flutter_test.dart';
import 'package:yako/ai/chat_provider.dart';
import 'package:yako/lists/lists.dart';
import 'package:yako/notes/notes.dart';
import 'package:yako/tasks/phone.dart';
import 'package:yako/tasks/repeat.dart';
import 'package:yako/tasks/task_planner.dart';
import 'package:yako/tasks/turkish.dart';

import 'fake_phone.dart';
import 'fake_store.dart';

void main() {
  test('yerel komut yalnızca sözün tamamıysa tanınır', () {
    for (final (text, name) in [
      ('Kapat', 'kapat'),
      ('Hey Yako, kapat!', 'kapat'),
      ('Kanka kapat', 'kapat'),
      ("112'yi ara kanka", 'ara'),
      ('dinlen', 'dinlen'),
      ('Kendini dinlenmeye al', 'dinlen'),
      ("112'yi ara", 'ara'),
      ('112 ara', 'ara'),
      ('yüz on ikiyi ara', 'ara'),
      ('Kafam karışık.', 'kafa_topla'),
      ('kafam karışık ne yapacağımı bilmiyorum', null),
      ('ışığı kapat', null),
      ('kapatma', null),
      ('biraz dinlen dedi', null),
      ("112'yi arama", null),
      ("112'yi ara dedi", null),
      ('1122 ara', null),
      ('ara', null),
      ('', null),
    ]) {
      expect(localCommand(text)?.name, name, reason: text);
    }
  });

  late FakePhone phone;
  late TaskPlanner planner;

  setUp(() {
    phone = FakePhone();
    planner = TaskPlanner(
      phone,
      notes: Notes(FakeStore()),
      lists: Lists(FakeStore()),
      memory: Notes.memory(FakeStore()),
      now: () => DateTime(2026, 12, 31, 21, 30),
    );
  });

  Future<TaskPlan> run(String name, Map<String, dynamic> args) async {
    final plan = await planner.plan(ToolCall(name, args));
    await plan.run?.call();
    return plan;
  }

  Matcher failsWith(String text) => throwsA(
    isA<TaskException>().having((e) => e.message, 'message', contains(text)),
  );

  test('alarm: gün, yineleme ve bozuk saat', () async {
    var plan = await run('alarm_kur', {'saat': 7, 'dakika': 0.0});
    expect(plan.after, 'Alarmı yarın 07:00 için kurdum.');
    plan = await run('alarm_kur', {'saat': 23, 'dakika': 5});
    expect(plan.after, contains('bugün 23:05'));
    plan = await run('alarm_kur', {
      'saat': 6,
      'dakika': 45,
      'gunler': ['Pazartesi', 'cuma'],
    });
    expect(plan.after, contains('her Pazartesi, Cuma 06:45'));
    expect(phone.done.last, 'alarm 6:45 [1, 5]');
    expect(run('alarm_kur', {'saat': 25, 'dakika': 0}), failsWith('saatini'));
  });

  test('hatırlatma: yerel saat, geçmiş zaman, izin', () async {
    final plan = await run('hatirlatma_kur', {
      'metin': 'ilaç',
      'zaman': '2027-01-01T09:00:00+03:00',
    });
    expect(plan.after, contains('yarın 09:00'));
    expect(phone.done.single, 'hatırlat 2027-01-01 09:00:00.000 ilaç');
    expect(
      run('hatirlatma_kur', {'metin': 'x', 'zaman': '2026-12-31T20:00'}),
      failsWith('geçmiş'),
    );
    phone.denied.add(Permit.notify);
    expect(
      run('hatirlatma_kur', {'metin': 'x', 'zaman': '2027-01-05T20:00'}),
      failsWith('bildirim izni'),
    );
  });

  for (final (args, spec, said) in [
    ({'yineleme': 'gunluk'}, 'D', 'her gün 09:00'),
    (
      {
        'yineleme': 'haftalik',
        'gunler': ['Cuma', 'Salı'],
      },
      'W:2,5',
      'her Salı ve Cuma 09:00',
    ),
    (
      {'yineleme': 'haftalik', 'gunler': weekdays.take(5).toList()},
      'W:1,2,3,4,5',
      'hafta içi her gün 09:00',
    ),
    ({'yineleme': 'aylik', 'ayin_gunu': 15}, 'M:15', 'her ayın 15. günü 09:00'),
    (
      {'yineleme': 'aralikli', 'aralik_dakika': 120},
      'H:120:9:22',
      '2 saatte bir, saat 9 ile 22 arasında',
    ),
    (
      {'yineleme': 'aralikli', 'aralik_dakika': 45, 'saat_araligi': '8-18'},
      'H:45:8:18',
      '45 dakikada bir, saat 8 ile 18 arasında',
    ),
  ]) {
    test('yinelenen: $said', () async {
      // İlk zaman geçmiş olsa da kabul edilir.
      final plan = await run('hatirlatma_kur', {
        'metin': 'ilaç',
        'zaman': '2026-12-31T09:00',
        ...args,
      });
      expect(plan.after, 'Tamam, hatırlatma kurdum: ilaç, $said.');
      expect(phone.done.single, 'hatırlat 2026-12-31 09:00:00.000 ilaç $spec');
      expect(Repeat.parse(spec), isNotNull);
      phone.waiting = [
        Reminder(
          1,
          DateTime(2027, 1, 1, 9),
          'ilaç',
          repeat: Repeat.parse(spec),
        ),
      ];
      expect(
        (await run('hatirlatmalari_oku', {})).after,
        contains('$said, ilaç'),
      );
    });
  }

  for (final (args, problem) in [
    ({'yineleme': 'aralikli', 'aralik_dakika': 5}, 'En sık 15'),
    (
      {'yineleme': 'aralikli', 'aralik_dakika': 60, 'saat_araligi': '23-9'},
      'saatler',
    ),
    ({'yineleme': 'haftalik'}, 'Hangi günler'),
    ({'yineleme': 'aylik', 'ayin_gunu': 40}, 'Ayın kaçında'),
  ]) {
    test('yinelenen sorun: $problem', () async {
      await expectLater(
        run('hatirlatma_kur', {
          'metin': 'x',
          'zaman': '2027-01-05T20:00',
          ...args,
        }),
        failsWith(problem),
      );
      expect(phone.done, isEmpty);
    });
  }

  test('hatırlatmalar okunur ve silinir', () async {
    expect((await run('hatirlatmalari_oku', {})).after, contains('yok'));
    phone.waiting = [
      Reminder(4, DateTime(2027, 1, 1, 9), 'İlaç iç'),
      Reminder(7, DateTime(2027, 1, 2, 9), 'Ekmek al'),
    ];
    expect(
      (await run('hatirlatmalari_oku', {})).after,
      '2 hatırlatman var. yarın 09:00, İlaç iç. 2 Ocak Cumartesi 2027 09:00, Ekmek al.',
    );
    await run('hatirlatma_sil', {'metin': 'ilac'});
    expect(phone.done, ['sil 4']);
    expect(run('hatirlatma_sil', {'metin': 'süt'}), failsWith('bulamadım'));
  });

  test('silinecek hatırlatma ekleri farklı söylense de bulunur', () {
    const texts = ['Su iç', 'Ekmek al', 'Süt al', 'Annemi ara', 'İlaç iç'];
    for (final (said, found) in [
      ('su içmeyi', ['Su iç']),
      ('su içme hatırlatmasını', ['Su iç']),
      ('ekmeği', ['Ekmek al']),
      ('ekmek almayı', ['Ekmek al']),
      ('sütü', ['Süt al']),
      ('annemi aramayı', ['Annemi ara']),
      ('ilacı', ['İlaç iç']),
      ('al', ['Ekmek al', 'Süt al']),
      ('hatırlatmayı', <String>[]),
      ('dişçi', <String>[]),
      ('', <String>[]),
    ]) {
      expect(similarTexts(said, texts, (t) => t), found, reason: said);
    }
  });

  test('takvim: bitiş verilmezse bir saat', () async {
    await run('takvime_ekle', {
      'baslik': 'Dişçi',
      'baslangic': '2027-01-04T15:00',
    });
    expect(
      phone.done.single,
      'takvim Dişçi 2027-01-04 15:00:00.000 2027-01-04 16:00:00.000',
    );
  });

  test('arama ve mesaj her zaman onay ister', () async {
    for (final (name, args) in [
      ('ara', {'kisi': 'annemi'}),
      ('ara', {'kisi': '0212 555 44 33'}),
      ('mesaj_yaz', {'kisi': 'Ayşe Kaya', 'metin': 'yoldayım'}),
      ('mesaj_yaz', {'kisi': 'Anne', 'metin': 'geldim', 'uygulama': 'sms'}),
    ]) {
      final plan = await planner.plan(ToolCall(name, args));
      expect(plan.confirm, contains('Onaylıyor musun?'), reason: '$args');
      expect(plan.detail, isNotEmpty);
    }
    expect(phone.done, isEmpty);
  });

  test('WhatsApp numarası ülke koduyla gider', () async {
    await run('mesaj_yaz', {'kisi': 'ayşe yılmaz', 'metin': 'selam'});
    expect(phone.done.single, 'wa 905321112233 selam');
    expect(internationalNumber('+90 533 444 55 66'), '905334445566');
    expect(internationalNumber('0049 30 123'), '4930123');
  });

  test('acil numara doğrudan aranmaz, çevirme ekranı açılır', () async {
    final plan = await run('ara', {'kisi': '112'});
    expect(plan.confirm, isNull);
    expect(phone.done, ['çevir 112']);
  });

  test('kişi belirsizse, yoksa veya izin yoksa söyler', () async {
    expect(run('ara', {'kisi': 'Ayşe'}), failsWith('Ayşe Yılmaz, Ayşe Kaya'));
    expect(run('ara', {'kisi': 'Mehmet'}), failsWith('bulamadım'));
    phone.denied.add(Permit.contacts);
    expect(run('ara', {'kisi': 'Anne'}), failsWith('rehber izni'));
  });

  test('uygulama ve yol tarifi', () async {
    await run('uygulama_ac', {'ad': 'you tube'});
    await run('uygulama_ac', {'ad': 'google'});
    await run('uygulama_ac', {'ad': 'haritalar'});
    await run('yol_tarifi', {'yer': 'Kadıköy', 'ulasim': 'yürüyüş'});
    expect(phone.done, ['aç yt', 'aç g', 'aç maps', 'git Kadıköy walking']);
    expect(run('uygulama_ac', {'ad': 'Netflix'}), failsWith('bulamadım'));
  });

  test('navigasyon: söylenen yol sorulmaz, söylenmeyen sorulur', () async {
    await run('yol_tarifi', {'yer': 'Bursa', 'yol': 'ücretsiz'});
    await run('yol_tarifi', {'yer': 'Bursa', 'yol': 'ücretli'});
    await run('yol_tarifi', {'yer': 'Bursa', 'ulasim': 'toplu taşıma'});
    expect(phone.done, [
      'git Bursa driving ücretsiz',
      'git Bursa driving',
      'yol Bursa transit',
    ]);
    final plan = await planner.plan(
      const ToolCall('yol_tarifi', {'yer': 'Bursa'}),
    );
    expect(plan.choice, isNotNull);
    expect(plan.run, isNull);
  });

  test('ücretli/ücretsiz cevabı', () {
    for (final (text, answer) in [
      ('ücretli', Answer.yes),
      ('Paralı yoldan git', Answer.yes),
      ('fark etmez', Answer.yes),
      ('ücretsiz olmasın', Answer.yes),
      ('Ücretsiz', Answer.no),
      ('ücretsizden', Answer.no),
      ('ücretli olmasın', Answer.no),
      ('vazgeçtim', Answer.cancel),
      ('ücretli mi ücretsiz mi', null),
      ('hava nasıl', null),
    ]) {
      expect(parseToll(text), answer, reason: text);
    }
  });

  test('onay sözleri; şüphede hayır', () {
    for (final yes in ['evet', 'Evet ara onu', 'TAMAM', 'olur gönder']) {
      expect(parseConsent(yes), isTrue, reason: yes);
    }
    for (final no in ['hayır', 'yok arama', 'evet yani hayır', 'İPTAL et']) {
      expect(parseConsent(no), isFalse, reason: no);
    }
    expect(parseConsent('hava nasıl'), isNull);
    expect(parseConsent(''), isNull);
  });

  group('notlar', () {
    Future<List<String>> texts() async => [
      for (final n in await planner.notes.all()) n.text,
    ];

    setUp(() async {
      final notes = planner.notes;
      await notes.add(DateTime(2026, 12, 29, 8), 'Anahtarı çekmeceye koydum');
      await notes.add(DateTime(2026, 12, 30, 20, 15), 'Süt bitti');
      await notes.add(DateTime(2026, 12, 31, 9), 'Arabanın lastiği inik');
    });

    test('not alınır, kilitliyken de', () async {
      const call = ToolCall('not_al', {'metin': 'Kapı şifresi değişti'});
      expect(planner.needsUnlock(call), isFalse);
      expect(planner.needsUnlock(const ToolCall('notlari_oku', {})), isTrue);
      final plan = await run(call.name, call.args);
      expect(plan.after, 'Not aldım: Kapı şifresi değişti');
      expect((await texts()).last, 'Kapı şifresi değişti');
    });

    for (final (args, said) in [
      ({'adet': 1}, 'bugün 09:00: Arabanın lastiği inik.'),
      (
        {'arama': 'anahtar'},
        '29 Aralık Salı 08:00: Anahtarı çekmeceye koydum.',
      ),
      (
        {'adet': 2},
        '3 not var, son 2 tanesi: bugün 09:00: Arabanın lastiği inik. '
            'dün 20:15: Süt bitti.',
      ),
    ]) {
      test('okur: $args', () async {
        expect((await run('notlari_oku', args)).after, said);
      });
    }

    test('bulunmayan not uydurulmaz', () {
      expect(run('notlari_oku', {'arama': 'pasaport'}), failsWith('bulamadım'));
    });

    test('ekler', () async {
      final plan = await run('not_duzelt', {
        'hangi': 'süt',
        'metin': 'ekmek de',
        'islem': 'ekle',
      });
      expect(plan.confirm, isNull);
      expect((await texts())[1], 'Süt bitti. ekmek de');
    });

    test('değiştirme ve silme onay ister', () async {
      for (final (name, args) in [
        ('not_duzelt', {'metin': 'Lastik tamam', 'islem': 'degistir'}),
        ('not_sil', <String, dynamic>{}),
      ]) {
        final plan = await planner.plan(ToolCall(name, args));
        expect(plan.confirm, contains('Arabanın lastiği inik'));
        expect(await texts(), contains('Arabanın lastiği inik'));
      }
      await run('not_sil', {'hangi': 'süt'});
      expect(await texts(), hasLength(2));
      expect(await texts(), isNot(contains('Süt bitti')));
    });

    test('hangi not belirsizse sorar', () async {
      await planner.notes.add(DateTime(2026, 12, 31, 10), 'Süt alındı');
      expect(run('not_sil', {'hangi': 'süt'}), failsWith('Hangisi'));
    });

    test('Samsung Notes', () async {
      await run('not_paylas', {'hangi': 'süt'});
      expect(phone.done, ['paylaş Süt bitti']);
    });

    test('bozuk dosyanın üzerine yazılmaz', () async {
      final store = FakeStore()..files['notlar'] = '[{"id":1,';
      await expectLater(
        Notes(store).add(DateTime(2027), 'yeni'),
        throwsA(isA<TaskException>()),
      );
      expect(store.files['notlar'], '[{"id":1,');
    });
  });

  group('listeler', () {
    Future<List<String>> shopping() async => [
      for (final i in await planner.lists.open(ListKind.shopping)) i.text,
    ];
    Future<TaskPlan> shop(String name, [Map<String, dynamic>? args]) =>
        run(name, {'liste': 'alisveris', ...?args});

    setUp(
      () => shop('listeye_ekle', {
        'ogeler': ['süt', 'badem sütü', 'iki ekmek'],
      }),
    );

    test('ekler, var olanı çoğaltmaz, kilitliyken de ekler', () async {
      const call = ToolCall('listeye_ekle', {});
      expect(planner.needsUnlock(call), isFalse);
      expect(planner.needsUnlock(const ToolCall('listeyi_oku', {})), isTrue);
      final plan = await shop('listeye_ekle', {
        'ogeler': ['Süt', 'peynir'],
      });
      expect(
        plan.after,
        'Alışveriş listene ekledim: peynir. Süt zaten listede.',
      );
      expect(await shopping(), ['süt', 'badem sütü', 'iki ekmek', 'peynir']);
    });

    test('okur, listeler karışmaz', () async {
      expect(
        (await shop('listeyi_oku')).after,
        'Alışveriş listende 3 şey var: süt, badem sütü ve iki ekmek.',
      );
      expect(
        (await run('listeyi_oku', {'liste': 'is'})).after,
        'İş listen boş.',
      );
    });

    test('alınanlar düşer, olmayan söylenir', () async {
      final plan = await shop('listede_isaretle', {
        'ogeler': ['sütü', 'ekmek', 'çay'],
      });
      expect(
        plan.after,
        'süt ve iki ekmek tamam. Geriye 1 şey kaldı. çay listede yok.',
      );
      expect(await shopping(), ['badem sütü']);
      expect(
        (await shop('listede_isaretle', {'hepsi': true})).after,
        contains('Liste bitti!'),
      );
      // Biten yeniden eklenebilir.
      await shop('listeye_ekle', {
        'ogeler': ['süt'],
      });
      expect(await shopping(), ['süt']);
    });

    test('belirsizse sorar, hiçbir şey düşmez', () async {
      await shop('listeye_ekle', {
        'ogeler': ['soya sütü'],
      });
      await shop('listeden_cikar', {
        'ogeler': ['süt'],
      });
      await expectLater(
        shop('listede_isaretle', {
          'ogeler': ['süt'],
        }),
        failsWith('Hangisi'),
      );
      expect(await shopping(), hasLength(3));
    });

    test('temizlemek onay ister, tek öğe istemez', () async {
      final all = await planner.plan(
        const ToolCall('listeden_cikar', {'liste': 'alisveris', 'hepsi': true}),
      );
      expect(all.confirm, contains('süt'));
      final one = await shop('listeden_cikar', {
        'ogeler': ['ekmek'],
      });
      expect(one.confirm, isNull);
      expect(await shopping(), ['süt', 'badem sütü']);
    });
  });

  test('anlatının sonu ayrılır', () {
    for (final (text, rest, end) in [
      ('Süt alacağım, bu kadar.', 'Süt alacağım,', Answer.yes),
      ('Bu kadar', '', Answer.yes),
      ('süt alacağım bu kadar kanka', 'süt alacağım', Answer.yes),
      ('tamam', '', Answer.yes),
      ('Vazgeç', '', Answer.cancel),
      ('süt bitti', 'süt bitti', null),
      ('tamam bir de kira var', 'tamam bir de kira var', null),
    ]) {
      expect(splitEnding(text), (rest, end), reason: text);
    }
  });

  test('öneriye cevap: evet, hayır veya düzeltme', () {
    for (final (text, answer) in [
      ('Evet, hepsini kaydet', Answer.yes),
      ('Hayır vazgeçtim', Answer.no),
      ('Evet kanka kaydet', Answer.yes),
      ('evet ama sütü çıkar', null),
      ('hayır dişçi salı günü', null),
      ('hepsini', null),
      ('', null),
    ]) {
      expect(parseApproval(text), answer, reason: text);
    }
  });

  test('anlatı tek onayda toplanır, zamanı geçen iş listeye düşer', () async {
    final plan = await planner.bundle(const [
      ToolCall('hatirlatma_kur', {
        'metin': 'dişçi',
        'zaman': '2027-01-01T09:00',
      }),
      ToolCall('hatirlatma_kur', {
        'metin': 'kargoyu sor',
        'zaman': '2026-12-31T09:00',
      }),
      ToolCall('hatirlatma_kur', {
        'metin': 'ilaç',
        'zaman': '2027-01-01T08:00',
        'yineleme': 'gunluk',
      }),
      ToolCall('listeye_ekle', {
        'liste': 'alisveris',
        'ogeler': ['süt', 'ekmek'],
      }),
      ToolCall('not_al', {'metin': 'Anahtar çekmecede'}),
    ]);
    expect(
      plan.confirm,
      'Şunları çıkardım. Alışveriş listesine: süt ve ekmek. '
      'İş listesine: kargoyu sor. '
      'Hatırlatma: yarın 09:00, dişçi; her gün 08:00, ilaç. '
      'Not: Anahtar çekmecede. Kaydedeyim mi?',
    );
    expect(phone.done, isEmpty);
    expect(await planner.notes.all(), isEmpty);
    await plan.run!();
    expect(phone.done, [
      'hatırlat 2027-01-01 09:00:00.000 dişçi',
      'hatırlat 2027-01-01 08:00:00.000 ilaç D',
    ]);
    expect(await planner.lists.open(), hasLength(3));
    expect((await planner.notes.all()).single.text, 'Anahtar çekmecede');
  });

  test('uydurulan işlev adı ve eksik kayıt sessizce kaybolmaz', () async {
    final plan = await planner.bundle(const [
      ToolCall('is_listesi_ekle', {
        'ogeler': ['muayeneyi araştır'],
      }),
      ToolCall('alisveris_ekle', {
        'ogeler': ['süt'],
      }),
    ]);
    expect(plan.result, contains('Alışveriş listesine: süt.'));
    expect(plan.result, contains('İş listesine: muayeneyi araştır.'));
    expect(
      planner.bundle(const [
        ToolCall('not_al', {'metin': 'x'}),
        ToolCall('ara', {'kisi': 'Anne'}),
      ]),
      failsWith('tam ayıramadım'),
    );
  });

  group('hafıza', () {
    setUp(() async {
      await run('hafizaya_al', {'bilgi': 'Kızımın adı Elif'});
      await run('hafizaya_al', {'bilgi': 'Kahveyi şekersiz içerim'});
    });

    test('saklar, çoğaltmaz, okur; kilitliyken kullanılmaz', () async {
      expect(
        (await run('hafizaya_al', {'bilgi': 'kızımın adı elif.'})).after,
        'Bunu zaten biliyorum.',
      );
      expect(
        (await run('hafizayi_oku', {})).after,
        'Aklımda 2 şey var. Kahveyi şekersiz içerim. Kızımın adı Elif.',
      );
      expect(await planner.facts(), hasLength(2));
      expect(await planner.notes.all(), isEmpty);
      phone.isLocked = true;
      expect(await planner.facts(), isEmpty);
      for (final name in ['hafizayi_oku', 'hafizadan_sil']) {
        expect(planner.needsUnlock(ToolCall(name, const {})), isTrue);
      }
    });

    test('değişen bilgi onayla eskisinin yerine geçer', () async {
      final plan = await run('hafizaya_al', {
        'bilgi': 'Kahveyi sütlü içerim',
        'eskisi': 'kahveyi şekersiz içerim',
      });
      expect(plan.confirm, contains('Kahveyi şekersiz içerim.'));
      expect(await planner.facts(), [
        'Kızımın adı Elif',
        'Kahveyi sütlü içerim',
      ]);
    });

    test('unutur; tam belli değilse önce sorar', () async {
      expect(
        (await planner.plan(const ToolCall('hafizadan_sil', {}))).confirm,
        contains('Kahveyi şekersiz'),
      );
      expect(
        (await planner.plan(
          const ToolCall('hafizadan_sil', {'hangi': 'kızım'}),
        )).confirm,
        contains('Elif'),
      );
      await expectLater(
        run('hafizadan_sil', {'hangi': 'araba plakası'}),
        failsWith('böyle bir şey yok'),
      );
      final plan = await run('hafizadan_sil', {'hangi': 'Kızımın adı Elif'});
      expect(plan.confirm, isNull);
      expect(plan.result, isNot(contains('Elif')));
      expect(await planner.facts(), ['Kahveyi şekersiz içerim']);
    });

    test('hepsini unutmak onay ister', () async {
      final plan = await run('hafizadan_sil', {'hepsi': true});
      expect(plan.confirm, contains('2 şeyin hepsini'));
      expect(await planner.facts(), isEmpty);
    });

    test('bozuk dosya sohbeti durdurmaz, üzerine yazılmaz', () async {
      final store = FakeStore()..files['hafiza'] = '[{';
      planner = TaskPlanner(
        phone,
        notes: Notes(FakeStore()),
        lists: Lists(FakeStore()),
        memory: Notes.memory(store),
      );
      expect(await planner.facts(), isEmpty);
      await expectLater(run('hafizayi_oku', {}), failsWith('bozulmuş'));
      await expectLater(
        run('hafizaya_al', {'bilgi': 'x'}),
        failsWith('bozulmuş'),
      );
      expect(store.files['hafiza'], '[{');
    });
  });

  test('her tanıtılan iş tanınıyor', () {
    for (final spec in TaskPlanner.specs) {
      expect(
        planner.plan(ToolCall(spec.name, const {})).catchError((Object e) {
          expect('$e', isNot(contains('henüz')));
          return const TaskPlan(result: '');
        }),
        completes,
      );
    }
  });
}
