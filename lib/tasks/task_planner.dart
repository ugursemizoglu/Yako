import '../ai/chat_provider.dart';
import '../notes/notes.dart';
import 'phone.dart';
import 'turkish.dart';

/// Yapılmaya hazır bir iş ve Yako'nun bu sırada söyleyecekleri.
class TaskPlan {
  const TaskPlan({
    this.choice,
    this.confirm,
    this.detail,
    this.before,
    this.run,
    this.after,
    this.rest = false,
    required this.result,
  });

  /// Doluysa önce bu sorulur, iş cevaba göre yeniden planlanır.
  final TaskChoice? choice;

  /// Doluysa iş yalnızca kullanıcı bu soruya evet derse yapılır.
  final String? confirm;

  /// Onay sorulurken ekranda gösterilen ayrıntı (numara, mesaj metni).
  final String? detail;

  /// Yako ekrandan çekilmeden önce söylenir.
  final String? before;
  final Future<void> Function()? run;
  final String? after;

  /// İş bitince Yako uyur, yalnızca "Hey Yako" bekler.
  final bool rest;

  /// Yapay zekaya bildirilen sonuç.
  final String result;
}

/// İki seçenekli soru.
class TaskChoice {
  const TaskChoice({
    required this.question,
    required this.no,
    required this.yes,
    required this.parse,
    required this.then,
  });

  final String question;

  /// Düğme yazıları.
  final String no;
  final String yes;

  /// Anlaşılmayan cevapta null; vazgeçilirse [Answer.cancel].
  final Answer? Function(String text) parse;
  final TaskPlan Function(bool yes) then;
}

/// Yapay zekanın istediği işi denetler ve [TaskPlan]'a çevirir.
class TaskPlanner {
  TaskPlanner(this.phone, {required this.notes, this.now = DateTime.now});

  /// Bir kerede sesli okunan en fazla not.
  static const maxNotesRead = 5;

  final PhoneActions phone;
  final Notes notes;
  final DateTime Function() now;

  static const _emergency = {'112', '110', '155', '156', '177'};

  /// [who] acil bir numaraysa yalnızca rakamları, değilse null.
  static String? _emergencyNumber(String who) {
    final digits = who.replaceAll(RegExp(r'\D'), '');
    return _emergency.contains(digits) ? digits : null;
  }

  static const specs = [
    ToolSpec(
      'alarm_kur',
      'Telefonun saat uygulamasında alarm kurar. Alarm bir sonraki o saatte '
          'çalar; yarından sonraki tek bir gün için hatirlatma_kur kullan.',
      {
        'type': 'object',
        'properties': {
          'saat': {'type': 'integer', 'description': '0-23'},
          'dakika': {'type': 'integer', 'description': '0-59'},
          'not': {'type': 'string', 'description': 'Alarmın adı'},
          'gunler': {
            'type': 'array',
            'description': 'Yalnızca her hafta yinelenecekse',
            'items': {'type': 'string', 'enum': weekdays},
          },
        },
        'required': ['saat', 'dakika'],
      },
    ),
    ToolSpec(
      'hatirlatma_kur',
      'Verilen zamanda sesli hatırlatır; cevap gelmezse 2 dakika arayla en '
          'fazla 5 kez söyler. "10 dakika sonra" gibi süreleri '
          'şu anki saatten hesapla.',
      {
        'type': 'object',
        'properties': {
          'metin': {'type': 'string', 'description': 'Hatırlatılacak şey'},
          'zaman': {
            'type': 'string',
            'description': 'Yerel zaman, örnek 2026-05-14T18:30',
          },
        },
        'required': ['metin', 'zaman'],
      },
    ),
    ToolSpec('hatirlatmalari_oku', 'Bekleyen hatırlatmaları sırayla okur.', {
      'type': 'object',
      'properties': <String, dynamic>{},
    }),
    ToolSpec('hatirlatma_sil', 'Bekleyen bir hatırlatmayı siler.', {
      'type': 'object',
      'properties': {
        'metin': {
          'type': 'string',
          'description': 'Silinecek hatırlatmanın metni veya bir kelimesi',
        },
      },
      'required': ['metin'],
    }),
    ToolSpec(
      'not_al',
      'Kullanıcının söylediğini not olarak saklar. "Not al", "şunu yaz", '
          '"aklında tut" deyince çağır. Zamanı söylenen işler için '
          'hatirlatma_kur kullan.',
      {
        'type': 'object',
        'properties': {
          'metin': {
            'type': 'string',
            'description':
                'Kullanıcının kendi sözleriyle, kısaltmadan; "not al" kısmı '
                'olmadan',
          },
        },
        'required': ['metin'],
      },
    ),
    ToolSpec(
      'notlari_oku',
      'Notları sesli okur veya notlarda arar. "Son notumu oku" veya '
          '"anahtarı nereye koydum demiştim?" gibi sorularda çağır; notların '
          'içini sen bilemezsin.',
      {
        'type': 'object',
        'properties': {
          'arama': {
            'type': 'string',
            'description':
                'Aranan en belirgin bir iki kelime, eksiz (örnek "anahtar"). '
                'Arama değilse boş bırak',
          },
          'adet': {
            'type': 'integer',
            'description': 'Sondan kaç not; "son notum" için 1, hepsi için boş',
          },
        },
      },
    ),
    ToolSpec('not_duzelt', 'Var olan bir notu değiştirir veya ona ekler.', {
      'type': 'object',
      'properties': {
        'hangi': {
          'type': 'string',
          'description': 'Notta geçen kelimeler; son not için boş bırak',
        },
        'metin': {
          'type': 'string',
          'description': 'Notun yeni hali veya eklenecek söz',
        },
        'islem': {
          'type': 'string',
          'enum': ['degistir', 'ekle'],
        },
      },
      'required': ['metin', 'islem'],
    }),
    ToolSpec('not_sil', 'Bir notu siler.', {
      'type': 'object',
      'properties': {
        'hangi': {
          'type': 'string',
          'description': 'Notta geçen kelimeler; son not için boş bırak',
        },
      },
    }),
    ToolSpec(
      'not_paylas',
      'Bir notu Samsung Notes uygulamasında açar; yalnızca kullanıcı Samsung '
          'Notes\'a göndermeyi isterse çağır.',
      {
        'type': 'object',
        'properties': {
          'hangi': {
            'type': 'string',
            'description': 'Notta geçen kelimeler; son not için boş bırak',
          },
        },
      },
    ),
    ToolSpec(
      'takvime_ekle',
      'Takvimde yeni etkinlik ekranını doldurup açar; kullanıcı kaydeder.',
      {
        'type': 'object',
        'properties': {
          'baslik': {'type': 'string'},
          'baslangic': {
            'type': 'string',
            'description': 'Yerel zaman, örnek 2026-05-14T18:30',
          },
          'bitis': {'type': 'string', 'description': 'Söylenmediyse boş bırak'},
          'yer': {'type': 'string'},
        },
        'required': ['baslik', 'baslangic'],
      },
    ),
    ToolSpec('ara', 'Rehberdeki bir kişiyi veya numarayı telefonla arar.', {
      'type': 'object',
      'properties': {
        'kisi': {
          'type': 'string',
          'description': 'Rehberdeki ad (eksiz, örnek "Ayşe") veya numara',
        },
      },
      'required': ['kisi'],
    }),
    ToolSpec('mesaj_yaz', 'Bir kişiye SMS veya WhatsApp mesajı hazırlar.', {
      'type': 'object',
      'properties': {
        'kisi': {
          'type': 'string',
          'description': 'Rehberdeki ad (eksiz, örnek "Ayşe") veya numara',
        },
        'metin': {
          'type': 'string',
          'description': 'Kullanıcının ağzından, gönderilecek metin',
        },
        'uygulama': {
          'type': 'string',
          'enum': ['sms', 'whatsapp'],
          'description': 'Söylenmediyse whatsapp',
        },
      },
      'required': ['kisi', 'metin'],
    }),
    ToolSpec('yol_tarifi', 'Haritalarda bir yere navigasyonu başlatır.', {
      'type': 'object',
      'properties': {
        'yer': {
          'type': 'string',
          'description': 'Yerin adı veya adresi, eksiz (örnek "Kadıköy")',
        },
        'yol': {
          'type': 'string',
          'enum': ['ücretli', 'ücretsiz'],
          'description': 'Söylenmediyse boş bırak, uygulama sorar',
        },
        'ulasim': {
          'type': 'string',
          'enum': ['araba', 'yürüyüş', 'toplu taşıma', 'bisiklet'],
        },
      },
      'required': ['yer'],
    }),
    ToolSpec('uygulama_ac', 'Telefonda kurulu bir uygulamayı açar.', {
      'type': 'object',
      'properties': {
        'ad': {'type': 'string', 'description': 'Uygulamanın adı'},
      },
      'required': ['ad'],
    }),
    ToolSpec(
      'kapat',
      'Çalan müziği veya videoyu durdurur ve ana ekrana döner. Kullanıcı '
          '"kapat", "YouTube\'u kapat" veya "müziği durdur" deyince çağır.',
      {'type': 'object', 'properties': <String, dynamic>{}},
    ),
    ToolSpec(
      'dinlen',
      'Yako dinlemeyi bırakır ve çağrılana kadar uyur. Kullanıcı Yako\'ya '
          '"dinlen", "kendini dinlenmeye al", "uyu", "sus artık" veya '
          '"görüşürüz" deyince çağır. Kullanıcının kendi dinlenmesi veya uykusu '
          'için çağırma.',
      {'type': 'object', 'properties': <String, dynamic>{}},
    ),
  ];

  /// Bunların ve acil aramanın dışındaki işler kilitli telefonda yapılmaz.
  bool needsUnlock(ToolCall call) => switch (call.name) {
    'hatirlatma_kur' || 'not_al' || 'kapat' || 'dinlen' => false,
    'ara' => _emergencyNumber('${call.args['kisi']}') == null,
    _ => true,
  };

  Future<TaskPlan> plan(ToolCall call) {
    final args = _Args(call.args);
    return switch (call.name) {
      'alarm_kur' => _alarm(args),
      'hatirlatma_kur' => _remind(args),
      'hatirlatmalari_oku' => _reminders(),
      'hatirlatma_sil' => _forget(args),
      'not_al' => _takeNote(args),
      'notlari_oku' => _readNotes(args),
      'not_duzelt' => _editNote(args),
      'not_sil' => _deleteNote(args),
      'not_paylas' => _shareNote(args),
      'takvime_ekle' => _event(args),
      'ara' => _call(args),
      'mesaj_yaz' => _message(args),
      'yol_tarifi' => _directions(args),
      'uygulama_ac' => _open(args),
      'kapat' => Future.value(
        TaskPlan(
          before: 'Kapatıyorum.',
          run: phone.close,
          result: 'Medya durduruldu, ana ekrana dönüldü',
        ),
      ),
      'dinlen' => Future.value(
        const TaskPlan(
          after: 'Tamam, dinleniyorum. Lazım olursam seslen.',
          rest: true,
          result: 'Yako dinlenmeye geçti',
        ),
      ),
      _ => throw const TaskException('Bunu henüz yapamıyorum.'),
    };
  }

  Future<TaskPlan> _alarm(_Args args) async {
    final hour = args.integer('saat');
    final minute = args.integer('dakika');
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      throw const TaskException('Alarmın saatini anlayamadım.');
    }
    final wanted = args.list('gunler').map(fold).toSet();
    final days = [
      for (final (i, day) in weekdays.indexed)
        if (wanted.contains(fold(day))) i + 1,
    ];
    final t = now();
    var at = DateTime(t.year, t.month, t.day, hour, minute);
    if (!at.isAfter(t)) at = DateTime(t.year, t.month, t.day + 1, hour, minute);
    final when = days.isEmpty
        ? describeTime(at, t)
        : '${days.length == 7 ? 'her gün' : 'her ${days.map((d) => weekdays[d - 1]).join(', ')}'} ${clock(at)}';
    return TaskPlan(
      run: () => phone.setAlarm(hour, minute, args.text('not'), days),
      after: 'Alarmı $when için kurdum.',
      result: 'Alarm kuruldu: $when',
    );
  }

  Future<TaskPlan> _remind(_Args args) async {
    final text = args.need('metin', 'Neyi hatırlatacağımı anlayamadım.');
    final at = args.time('zaman');
    if (at == null) {
      throw const TaskException('Ne zaman hatırlatacağımı anlayamadım.');
    }
    if (!at.isAfter(now())) {
      throw const TaskException('O saat geçmiş. Ne zaman hatırlatayım?');
    }
    if (!await phone.allow(Permit.notify)) {
      throw const TaskException(
        'Hatırlatabilmem için bildirim izni gerekiyor. Telefonun ayarlarından '
        'Yako uygulamasına izin verebilirsin.',
      );
    }
    final when = describeTime(at, now());
    return TaskPlan(
      run: () => phone.remind(at, text),
      after: 'Tamam, $when için hatırlatma kurdum: $text.',
      result: 'Hatırlatma kuruldu: $when, $text',
    );
  }

  Future<TaskPlan> _reminders() async {
    final list = await phone.reminders();
    if (list.isEmpty) {
      return const TaskPlan(
        after: 'Bekleyen bir hatırlatman yok.',
        result: 'Hatırlatma yok',
      );
    }
    final lines = [
      for (final r in list) '${describeTime(r.at, now())}, ${r.text}',
    ].join('. ');
    return TaskPlan(
      after: '${list.length} hatırlatman var. $lines.',
      result: lines,
    );
  }

  Future<TaskPlan> _forget(_Args args) async {
    final found = similarTexts(
      args.text('metin'),
      await phone.reminders(),
      (r) => r.text,
    );
    if (found.isEmpty) {
      throw const TaskException('Böyle bir hatırlatma bulamadım.');
    }
    if (found.length > 1) {
      throw TaskException(
        'Buna uyan ${found.length} hatırlatma var: '
        '${found.map((r) => '${describeTime(r.at, now())}, ${r.text}').join('; ')}. '
        'Hangisini sileyim?',
      );
    }
    return TaskPlan(
      run: () => phone.forget(found.single.id),
      after: 'Sildim: ${found.single.text}.',
      result: 'Hatırlatma silindi: ${found.single.text}',
    );
  }

  Future<TaskPlan> _takeNote(_Args args) async {
    final text = args.need('metin', 'Ne not alacağımı anlayamadım.');
    return TaskPlan(
      run: () => notes.add(now(), text),
      after: 'Not aldım: $text',
      result: 'Not alındı: $text',
    );
  }

  Future<TaskPlan> _readNotes(_Args args) async {
    final all = await notes.all();
    if (all.isEmpty) {
      return const TaskPlan(after: 'Henüz notun yok.', result: 'Not yok');
    }
    final query = args.text('arama');
    final found = query.isEmpty ? all : similarTexts(query, all, (n) => n.text);
    if (found.isEmpty) {
      throw TaskException('Notlarında $query ile ilgili bir şey bulamadım.');
    }
    final wanted = (args.integer('adet') ?? maxNotesRead).clamp(
      1,
      maxNotesRead,
    );
    // En yenisi önce.
    final read = found.reversed.take(wanted).toList();
    final lines = [
      for (final n in read) '${describeTime(n.at, now())}: ${_ended(n.text)}',
    ].join(' ');
    final only = found.length == 1 || args.integer('adet') == 1;
    final count = only
        ? ''
        : found.length > read.length
        ? '${found.length} not var, son ${read.length} tanesi: '
        : '${found.length} not var. ';
    return TaskPlan(after: '$count$lines', result: '$count$lines');
  }

  Future<TaskPlan> _editNote(_Args args) async {
    final text = args.need('metin', 'Nota ne yazacağımı anlayamadım.');
    final note = await _findNote(args);
    if (args.text('islem') == 'ekle') {
      final longer = '${_ended(note.text)} $text';
      return TaskPlan(
        run: () => notes.edit(note.id, longer),
        after: 'Ekledim. Not şimdi şöyle: $longer',
        result: 'Nota eklendi: $longer',
      );
    }
    return TaskPlan(
      confirm:
          '${_short(note.text)} Bu notun yerine şunu yazayım mı: '
          '${_ended(text)}',
      detail: text,
      run: () => notes.edit(note.id, text),
      after: 'Notu değiştirdim.',
      result: 'Not değiştirildi: $text',
    );
  }

  Future<TaskPlan> _deleteNote(_Args args) async {
    final note = await _findNote(args);
    return TaskPlan(
      confirm: 'Şu notu sileyim mi: ${_short(note.text)}',
      detail: describeTime(note.at, now()),
      run: () => notes.remove(note.id),
      after: 'Notu sildim.',
      result: 'Not silindi: ${note.text}',
    );
  }

  Future<TaskPlan> _shareNote(_Args args) async {
    final note = await _findNote(args);
    return TaskPlan(
      before: 'Samsung Notes\'u açıyorum, kaydetmeyi unutma.',
      run: () => phone.shareNote(note.text),
      result: 'Not Samsung Notes içinde açıldı, kaydetmek kullanıcıda',
    );
  }

  /// "hangi" boşsa son not.
  Future<Note> _findNote(_Args args) async {
    final all = await notes.all();
    if (all.isEmpty) throw const TaskException('Henüz notun yok.');
    final query = args.text('hangi');
    if (query.isEmpty) return all.last;
    final found = similarTexts(query, all, (n) => n.text);
    if (found.isEmpty) throw const TaskException('Böyle bir not bulamadım.');
    if (found.length > 1) {
      throw TaskException(
        'Buna uyan ${found.length} not var: '
        '${found.reversed.take(3).map((n) => _short(n.text)).join(' ')} '
        'Hangisi?',
      );
    }
    return found.single;
  }

  /// Arkasından gelen cümleyle karışmasın.
  static String _ended(String text) =>
      RegExp(r'[.!?…]$').hasMatch(text) ? text : '$text.';

  static String _short(String text) => text.length <= 90
      ? _ended(text)
      : '${text.substring(0, text.lastIndexOf(' ', 90).clamp(40, 90))}…';

  Future<TaskPlan> _event(_Args args) async {
    final title = args.need('baslik', 'Takvime ne ekleyeceğimi anlayamadım.');
    final start = args.time('baslangic');
    if (start == null) {
      throw const TaskException('Etkinliğin zamanını anlayamadım.');
    }
    final wantedEnd = args.time('bitis');
    final end = wantedEnd != null && wantedEnd.isAfter(start)
        ? wantedEnd
        : start.add(const Duration(hours: 1));
    return TaskPlan(
      before:
          '$title, ${describeTime(start, now())}. Takvimi açıyorum, kaydetmeyi '
          'unutma.',
      run: () => phone.addEvent(title, start, end, args.text('yer')),
      result: 'Takvim ekranı dolduruldu, kaydetmek kullanıcıda',
    );
  }

  Future<TaskPlan> _call(_Args args) async {
    final who = args.need('kisi', 'Kimi arayacağımı anlayamadım.');
    if (_emergencyNumber(who) case final number?) {
      // Android acil numaraları uygulamalara aratmaz; zaman da kaybettirme.
      return TaskPlan(
        before: await phone.locked()
            ? '$number numarasını tuşla ve ara.'
            : null,
        run: () => phone.dial(number),
        result: '$number çevirme ekranında, aramayı kullanıcı başlatacak',
      );
    }
    final person = await _find(who);
    if (!await phone.allow(Permit.call)) {
      throw const TaskException('Arayabilmem için telefon izni gerekiyor.');
    }
    return TaskPlan(
      confirm: '${person.name} aranacak. Onaylıyor musun?',
      detail: person.id,
      before: 'Arıyorum.',
      run: () => phone.call(person.id),
      result: '${person.name} arandı',
    );
  }

  Future<TaskPlan> _message(_Args args) async {
    final who = args.need('kisi', 'Kime yazacağımı anlayamadım.');
    final text = args.need('metin', 'Ne yazacağımı anlayamadım.');
    final sms = args.text('uygulama') == 'sms';
    final person = await _find(who);
    final app = sms ? 'SMS' : 'WhatsApp';
    return TaskPlan(
      confirm: '${person.name} için $app mesajı: $text. Onaylıyor musun?',
      detail: person.id,
      before: 'Mesajı hazırladım, göndermek için gönder tuşuna bas.',
      run: () => sms
          ? phone.writeSms(person.id, text)
          : phone.writeWhatsApp(internationalNumber(person.id), text),
      result: 'Mesaj $app içinde hazırlandı, göndermek kullanıcıda',
    );
  }

  /// Numarayı olduğu gibi, adı rehberden bulur.
  Future<Entry> _find(String who) async {
    if (RegExp(r'^\+?[\d\s()-]{3,}$').hasMatch(who)) return Entry(who, who);
    if (!await phone.allow(Permit.contacts)) {
      throw const TaskException(
        'Kişiyi bulabilmem için rehber izni gerekiyor. İstersen numarayı '
        'söyleyebilirsin.',
      );
    }
    final found = bestMatches(who, await phone.contacts(), (e) => e.name);
    if (found.isEmpty) throw TaskException('Rehberde $who bulamadım.');
    final numbers = {for (final e in found) internationalNumber(e.id)};
    if (numbers.length > 1) {
      final names = found.map((e) => e.name).toSet();
      throw TaskException(
        names.length == 1
            ? 'Rehberde birden çok ${names.single} var. Numarasını söyler misin?'
            : 'Birkaç kişi buldum: ${names.take(4).join(', ')}. Hangisi?',
      );
    }
    return found.first;
  }

  Future<TaskPlan> _directions(_Args args) async {
    final place = args.need('yer', 'Nereye gideceğini anlayamadım.');
    final mode = switch (args.text('ulasim')) {
      'yürüyüş' => 'walking',
      'toplu taşıma' => 'transit',
      'bisiklet' => 'bicycling',
      _ => 'driving',
    };
    if (mode == 'transit') {
      // Google Haritalar toplu taşımada navigasyonu dışarıdan başlattırmıyor.
      return TaskPlan(
        before: '$place için yol tarifini açıyorum.',
        run: () => phone.directions(place, mode),
        result: 'Yol tarifi açıldı: $place',
      );
    }
    if (mode != 'driving') {
      return TaskPlan(
        before: '$place için navigasyonu başlatıyorum.',
        run: () => phone.navigate(place, mode),
        result: 'Navigasyon başlatıldı: $place',
      );
    }
    TaskPlan drive(bool toll) => TaskPlan(
      before:
          '$place için ${toll ? 'ücretli yollar açık' : 'ücretsiz yoldan'} '
          'navigasyonu başlatıyorum.',
      run: () => phone.navigate(place, mode, avoidTolls: !toll),
      result:
          'Navigasyon başlatıldı: $place, '
          'ücretli yollar ${toll ? 'serbest' : 'hariç'}',
    );
    return switch (args.text('yol')) {
      'ücretli' => drive(true),
      'ücretsiz' => drive(false),
      _ => TaskPlan(
        choice: TaskChoice(
          question: '$place için ücretli yoldan mı, ücretsizden mi?',
          no: 'Ücretsiz',
          yes: 'Ücretli',
          parse: parseToll,
          then: drive,
        ),
        result: 'Yol seçilmedi',
      ),
    };
  }

  Future<TaskPlan> _open(_Args args) async {
    final name = args.need('ad', 'Hangi uygulamayı açacağımı anlayamadım.');
    final found = bestMatches(name, await phone.apps(), (e) => e.name);
    if (found.isEmpty) {
      throw TaskException('Telefonunda $name uygulamasını bulamadım.');
    }
    // Belirsizse en kısa ad: "Google" için "Google Haritalar" değil "Google".
    final app = found.reduce((a, b) => b.name.length < a.name.length ? b : a);
    return TaskPlan(
      before: '${app.name} açılıyor.',
      run: () => phone.open(app.id),
      result: '${app.name} açıldı',
    );
  }
}

final _address = RegExp(r'^(hey )?(yako|yakamoz) | (yako|yakamoz)$');
final _call112 = RegExp(r'^(112|1 1 2|yuz on iki|bir bir iki) ?(yi|i)? ara$');

/// Yapay zekaya sormadan yapılan komutlar. Yalnızca sözün tamamı komutsa
/// tanınır; "fırını kapat" veya "112'yi arama" komut değildir.
ToolCall? localCommand(String text) {
  final words = fold(text).replaceAll(_address, '');
  if (_call112.hasMatch(words)) return const ToolCall('ara', {'kisi': '112'});
  return switch (words) {
    'kapat' => const ToolCall('kapat', {}),
    'dinlen' || 'kendini dinlenmeye al' => const ToolCall('dinlen', {}),
    _ => null,
  };
}

/// Yapay zekadan gelen, türüne güvenilmeyen değerler.
class _Args {
  const _Args(this._map);
  final Map<String, dynamic> _map;

  String text(String key) => _map[key]?.toString().trim() ?? '';

  String need(String key, String problem) {
    final value = text(key);
    if (value.isEmpty) throw TaskException(problem);
    return value;
  }

  int? integer(String key) => switch (_map[key]) {
    final num n => n.toInt(),
    final String s => int.tryParse(s),
    _ => null,
  };

  List<String> list(String key) => switch (_map[key]) {
    final List<dynamic> l => [for (final e in l) '$e'],
    _ => const [],
  };

  /// Saat dilimi yazılmışsa atılır; model hep yerel saati kasteder.
  DateTime? time(String key) => DateTime.tryParse(
    text(key).replaceFirst(RegExp(r'(Z|[+-]\d\d:?\d\d)$'), ''),
  );
}
