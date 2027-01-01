import '../ai/chat_provider.dart';
import '../library/language.dart';
import '../lists/lists.dart';
import '../notes/notes.dart';
import 'phone.dart';
import 'repeat.dart';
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
    this.collect = false,
    this.study,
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

  /// Yako uzun bir anlatıyı dinleyip [TaskPlanner.bundle] ile ayırır.
  final bool collect;

  /// Bu dilde ders açılır, sohbet durur.
  final Language? study;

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
  TaskPlanner(
    this.phone, {
    required this.notes,
    required this.lists,
    required this.memory,
    this.now = DateTime.now,
  });

  /// Bir kerede sesli okunan en fazla not.
  static const maxNotesRead = 5;

  /// Hepsi her sohbette yapay zekaya gittiği için sınırlı.
  static const maxFacts = 100;

  final PhoneActions phone;
  final Notes notes;
  final Lists lists;

  /// Kullanıcı hakkında akılda tutulanlar.
  final Notes memory;
  final DateTime Function() now;

  static const _emergency = {'112', '110', '155', '156', '177'};

  /// [who] acil bir numaraysa yalnızca rakamları, değilse null.
  static String? _emergencyNumber(String who) {
    final digits = who.replaceAll(RegExp(r'\D'), '');
    return _emergency.contains(digits) ? digits : null;
  }

  static const _listName = {
    'type': 'string',
    'enum': ['alisveris', 'is'],
  };
  static const _listItems = {
    'type': 'array',
    'items': {'type': 'string'},
    'description': 'Listedeki adları, eksiz',
  };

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
            'description':
                'Yerel zaman, örnek 2026-05-14T18:30. Yinelenecekse ilk sefer',
          },
          'yineleme': {
            'type': 'string',
            'enum': ['aralikli', 'gunluk', 'haftalik', 'aylik'],
            'description':
                'Yalnızca yinelenecekse. "İki saatte bir" aralikli, "her gün" '
                'gunluk, "her salı" veya "hafta içi" haftalik, "her ayın '
                '15\'i" aylik',
          },
          'gunler': {
            'type': 'array',
            'description': 'haftalik için',
            'items': {'type': 'string', 'enum': weekdays},
          },
          'ayin_gunu': {'type': 'integer', 'description': 'aylik için, 1-31'},
          'aralik_dakika': {
            'type': 'integer',
            'description': 'aralikli için; iki saat 120',
          },
          'saat_araligi': {
            'type': 'string',
            'description':
                'Yalnızca kullanıcı "sekizden yirmiye kadar" gibi iki saat '
                'söylediyse, iki saatin arasına tire koyarak. Söylemediyse bu '
                'alanı hiç yazma; '
                'şu anki saati kullanma',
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
      'Kullanıcının söylediğini not olarak saklar. "Not al", "şunu yaz" '
          'deyince çağır. Eşyanın yeri veya bir fikir gibi gündelik bilgiler '
          '"aklında tut" dense de nottur. Zamanı söylenen işler için '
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
      'hafizaya_al',
      'Kullanıcının kendisi, yakınları, sevdikleri veya alışkanlıkları '
          'hakkında kalıcı bir bilgiyi aklında tutar. Yalnızca kullanıcı "bunu '
          'unutma", "aklında tut", "bunu bil" gibi bir sözle isterse çağır. '
          'Zamanı söylenen işler için hatirlatma_kur kullan.',
      {
        'type': 'object',
        'properties': {
          'bilgi': {
            'type': 'string',
            'description':
                'Kullanıcının ağzından, tek başına anlaşılan kısa cümle; '
                '"bunu" gibi sözlerin yerine neyin kastedildiğini yaz',
          },
          'eskisi': {
            'type': 'string',
            'description':
                'Yalnızca yeni bilgi, aklında tuttuklarından birinin yerine '
                'geçiyorsa o bilgi, aynen',
          },
        },
        'required': ['bilgi'],
      },
    ),
    ToolSpec(
      'hafizayi_oku',
      'Kullanıcı hakkında akılda tutulanların hepsini sesli okur. "Hakkımda ne '
          'biliyorsun?", "aklında neler var?" deyince çağır. Tek bir bilgi '
          'sorulursa çağırma, biliyorsan kendin cevapla.',
      {'type': 'object', 'properties': <String, dynamic>{}},
    ),
    ToolSpec(
      'hafizadan_sil',
      'Akılda tutulan bir bilgiyi unutur. "Bunu unut", "artık bunu bilme" '
          'deyince çağır.',
      {
        'type': 'object',
        'properties': {
          'hangi': {
            'type': 'string',
            'description':
                'Unutulacak bilgi, aklında tuttuklarındaki haliyle aynen. '
                'Hangisi olduğu belli değilse boş bırak',
          },
          'hepsi': {
            'type': 'boolean',
            'description': 'Yalnızca "hakkımdaki her şeyi unut" için',
          },
        },
      },
    ),
    ToolSpec(
      'listeye_ekle',
      'Alışveriş listesine veya iş (yapılacaklar) listesine ekler. "Süt ve '
          'ekmek alınacak", "listeye yaz" deyince çağır.',
      {
        'type': 'object',
        'properties': {
          'liste': _listName,
          'ogeler': {
            'type': 'array',
            'items': {'type': 'string'},
            'description':
                'Her şey ayrı öğe, miktarıyla (örnek "iki litre süt")',
          },
        },
        'required': ['liste', 'ogeler'],
      },
    ),
    ToolSpec('listeyi_oku', 'Listede duranları sesli okur.', {
      'type': 'object',
      'properties': {'liste': _listName},
      'required': ['liste'],
    }),
    ToolSpec(
      'listede_isaretle',
      'Alınan veya yapılan şeyleri listeden düşer. Kullanıcı listedeki bir şey '
          'için "aldım", "yaptım", "hallettim" deyince çağır.',
      {
        'type': 'object',
        'properties': {
          'liste': _listName,
          'ogeler': _listItems,
          'hepsi': {'type': 'boolean', 'description': '"Hepsini aldım" için'},
        },
        'required': ['liste'],
      },
    ),
    ToolSpec(
      'listeden_cikar',
      'Vazgeçilen şeyleri listeden siler veya listeyi temizler.',
      {
        'type': 'object',
        'properties': {
          'liste': _listName,
          'ogeler': _listItems,
          'hepsi': {
            'type': 'boolean',
            'description': 'Listeyi temizlemek için',
          },
        },
        'required': ['liste'],
      },
    ),
    ToolSpec(
      'kafa_topla',
      'Kullanıcının dağınık anlattıklarını dinler; not, iş ve hatırlatma olarak '
          'ayırıp onaya sunar. "Kafam karışık", "kafam çok dolu" veya '
          '"aklımdakileri toparla" deyince çağır. Üzgün veya dertliyse çağırma, '
          'onunla konuş.',
      {'type': 'object', 'properties': <String, dynamic>{}},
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

  /// Dağınık bir anlatı yalnızca bunlara ayrılır.
  static final sortSpecs = [
    for (final spec in specs)
      if (const {
        'hatirlatma_kur',
        'not_al',
        'listeye_ekle',
      }.contains(spec.name))
        spec,
  ];

  /// Bunların ve acil aramanın dışındaki işler kilitli telefonda yapılmaz.
  bool needsUnlock(ToolCall call) => switch (call.name) {
    'hatirlatma_kur' ||
    'not_al' ||
    'hafizaya_al' ||
    'listeye_ekle' ||
    'kafa_topla' ||
    'kapat' ||
    'dinlen' => false,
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
      'hafizaya_al' => _learn(args),
      'hafizayi_oku' => _recall(),
      'hafizadan_sil' => _unlearn(args),
      'listeye_ekle' => _addToList(args),
      'listeyi_oku' => _readList(args),
      'listede_isaretle' => _finishItems(args),
      'listeden_cikar' => _removeItems(args),
      'kafa_topla' => Future.value(
        const TaskPlan(
          before: 'Anlat, dinliyorum. Bitince "bu kadar" de.',
          collect: true,
          result: 'Dinlendi',
        ),
      ),
      'dil_calis' => Future.value(
        TaskPlan(
          before: 'Tamam, çalışalım.',
          study: Language.of(args.text('dil')),
          result: 'Ders açıldı',
        ),
      ),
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

  /// Bir anlatıdan çıkan kayıtları tek onayda toplar.
  Future<TaskPlan> bundle(List<ToolCall> calls) async {
    final noted = <String>[];
    final items = <ListItem>[];
    final timed = <Reminder>[];
    for (final call in calls) {
      final args = _Args(call.args);
      final text = args.text('metin');
      final wanted = args.list('ogeler');
      switch (call.name) {
        case 'hatirlatma_kur' when text.isNotEmpty:
          try {
            timed.add(_wanted(args));
          } on TaskException {
            // Zamanı geçmiş veya anlaşılmamış iş kaybolmasın.
            items.add(ListItem(ListKind.todo, text));
          }
        // Gemini bazen "is_listesi_ekle" gibi bir ad uyduruyor; ada değil
        // içeriğe bakılır ki iş sessizce kaybolmasın.
        case _ when wanted.isNotEmpty:
          final kind =
              ListKind.of(args.text('liste')) ??
              (call.name.contains(ListKind.shopping.id)
                  ? ListKind.shopping
                  : ListKind.todo);
          items.addAll(wanted.map((t) => ListItem(kind, t)));
        case _ when text.isNotEmpty:
          noted.add(text);
        default:
          throw const TaskException('Anlattıklarını tam ayıramadım.');
      }
    }
    final lines = [
      for (final kind in ListKind.values)
        if (items.where((i) => i.kind == kind) case final own
            when own.isNotEmpty)
          '${kind.title} listesine: ${joinWords(own.map((i) => i.text))}.',
      if (timed.isNotEmpty)
        'Hatırlatma: ${_ended(timed.map((r) => '${_when(r)}, ${r.text}').join('; '))}',
      for (final text in noted) 'Not: ${_ended(text)}',
    ].join(' ');
    if (lines.isEmpty) {
      throw const TaskException('Bunlardan kaydedecek bir şey çıkaramadım.');
    }
    if (timed.isNotEmpty) await _needNotify();
    return TaskPlan(
      confirm: 'Şunları çıkardım. $lines Kaydedeyim mi?',
      run: () async {
        if (noted.isNotEmpty) {
          await notes.addAll([for (final text in noted) (now(), text)]);
        }
        await lists.add(items);
        for (final r in timed) {
          await phone.remind(r.at, r.text, repeat: r.repeat);
        }
      },
      after: 'Hepsini kaydettim. Artık aklında tutmana gerek yok.',
      result: 'Kaydedildi. $lines',
    );
  }

  /// İstenen hatırlatma; henüz kurulmadığı için kimliği 0.
  Reminder _wanted(_Args args) {
    final text = args.need('metin', 'Neyi hatırlatacağımı anlayamadım.');
    final repeat = _repeat(args);
    final at = args.time('zaman');
    if (at == null) {
      throw const TaskException('Ne zaman hatırlatacağımı anlayamadım.');
    }
    if (repeat == null && !at.isAfter(now())) {
      throw const TaskException('O saat geçmiş. Ne zaman hatırlatayım?');
    }
    return Reminder(0, at, text, repeat: repeat);
  }

  Future<void> _needNotify() async {
    if (!await phone.allow(Permit.notify)) {
      throw const TaskException(
        'Hatırlatabilmem için bildirim izni gerekiyor. Telefonun ayarlarından '
        'Yako uygulamasına izin verebilirsin.',
      );
    }
  }

  Future<TaskPlan> _remind(_Args args) async {
    final wanted = _wanted(args);
    final Reminder(:at, :text, :repeat) = wanted;
    await _needNotify();
    final when = _when(wanted);
    if (repeat != null) {
      return TaskPlan(
        run: () => phone.remind(at, text, repeat: repeat),
        after: 'Tamam, hatırlatma kurdum: $text, $when.',
        result: 'Yinelenen hatırlatma kuruldu: $when, $text',
      );
    }
    return TaskPlan(
      run: () => phone.remind(at, text),
      after: 'Tamam, $when için hatırlatma kurdum: $text.',
      result: 'Hatırlatma kuruldu: $when, $text',
    );
  }

  Repeat? _repeat(_Args args) {
    switch (args.text('yineleme')) {
      case 'gunluk':
        return const Repeat.daily();
      case 'haftalik':
        final wanted = args.list('gunler').map(fold).toSet();
        final days = [
          for (final (i, day) in weekdays.indexed)
            if (wanted.contains(fold(day))) i + 1,
        ];
        if (days.isEmpty) {
          throw const TaskException('Hangi günler hatırlatayım?');
        }
        return Repeat.weekly(days);
      case 'aylik':
        final day = args.integer('ayin_gunu') ?? args.time('zaman')?.day ?? 0;
        if (day < 1 || day > 31) {
          throw const TaskException('Ayın kaçında hatırlatayım?');
        }
        return Repeat.monthly(day);
      case 'aralikli':
        final minutes = args.integer('aralik_dakika') ?? 0;
        if (minutes < Repeat.minMinutes) {
          throw const TaskException(
            'En sık ${Repeat.minMinutes} dakikada bir hatırlatabilirim. '
            'Kaç dakikada bir olsun?',
          );
        }
        final hours = args.text('saat_araligi');
        if (hours.isEmpty) return Repeat.every(minutes);
        final match = RegExp(r'^(\d{1,2})(?::\d\d)?\s*-\s*(\d{1,2})(?::\d\d)?$')
            .firstMatch(hours);
        final from = int.parse(match?[1] ?? '0');
        final to = int.parse(match?[2] ?? '0');
        if (from >= to || to > 23) {
          throw const TaskException('Hangi saatler arasında hatırlatayım?');
        }
        return Repeat.every(minutes, from: from, to: to);
    }
    return null;
  }

  /// "yarın 09:00", "her gün 09:00"
  String _when(Reminder r) =>
      r.repeat?.describe(r.at) ?? describeTime(r.at, now());

  Future<TaskPlan> _reminders() async {
    final list = await phone.reminders();
    if (list.isEmpty) {
      return const TaskPlan(
        after: 'Bekleyen bir hatırlatman yok.',
        result: 'Hatırlatma yok',
      );
    }
    final lines = [for (final r in list) '${_when(r)}, ${r.text}'].join('. ');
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
        '${found.map((r) => '${_when(r)}, ${r.text}').join('; ')}. '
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

  /// Sohbette kullanılacak bilgiler. Kilitliyken başkası sorabileceği için
  /// boştur; dosya bozuksa da sohbet sürer, sorunu [_recall] söyler.
  Future<List<String>> facts() async {
    try {
      if (await phone.locked()) return const [];
      final all = await memory.all();
      return [
        for (final f in all.skip(
          all.length > maxFacts ? all.length - maxFacts : 0,
        ))
          f.text,
      ];
    } on TaskException {
      return const [];
    }
  }

  Future<TaskPlan> _learn(_Args args) async {
    final text = args.need('bilgi', 'Neyi aklımda tutacağımı anlayamadım.');
    final all = await memory.all();
    if (all.any((f) => fold(f.text) == fold(text))) {
      return const TaskPlan(
        after: 'Bunu zaten biliyorum.',
        result: 'Zaten akılda',
      );
    }
    final old = fold(args.text('eskisi'));
    final replaced = all
        .where((f) => old.isNotEmpty && fold(f.text) == old)
        .firstOrNull;
    if (replaced != null) {
      return TaskPlan(
        confirm:
            'Aklımda şu var: ${_ended(replaced.text)} Yerine şunu yazayım mı: '
            '${_ended(text)}',
        detail: text,
        run: () => memory.edit(replaced.id, text),
        after: 'Tamam, yenisini aklımda tutuyorum.',
        result: 'Bilgi değişti: $text',
      );
    }
    if (all.length >= maxFacts) {
      throw const TaskException(
        'Aklım doldu. Ayarlardaki hafızadan birkaçını siler misin?',
      );
    }
    return TaskPlan(
      run: () => memory.add(now(), text),
      after: 'Aklımda: $text',
      result: 'Akılda tutuldu: $text',
    );
  }

  Future<TaskPlan> _recall() async {
    const most = 10;
    final all = await memory.all();
    if (all.isEmpty) {
      return const TaskPlan(
        after:
            'Hakkında henüz bir şey bilmiyorum. "Bunu unutma" dersen '
            'aklımda tutarım.',
        result: 'Hafıza boş',
      );
    }
    final said = [
      'Aklımda ${all.length} şey var.',
      for (final f in all.reversed.take(most)) _ended(f.text),
      if (all.length > most) 'Kalanını ayarlarda görebilirsin.',
    ].join(' ');
    return TaskPlan(after: said, result: said);
  }

  Future<TaskPlan> _unlearn(_Args args) async {
    final all = await memory.all();
    if (all.isEmpty) throw const TaskException('Aklımda zaten bir şey yok.');
    if (args.flag('hepsi')) {
      return TaskPlan(
        confirm: 'Hakkında bildiğim ${all.length} şeyin hepsini unutayım mı?',
        run: memory.clear,
        after: 'Hepsini unuttum.',
        result: 'Hafıza silindi',
      );
    }
    final query = args.text('hangi');
    final found = query.isEmpty
        ? [all.last]
        : namedItems(query, all, (f) => f.text);
    if (found.isEmpty) {
      throw const TaskException('Aklımda böyle bir şey yok.');
    }
    if (found.length > 1) {
      throw TaskException(
        'Buna uyan ${found.length} şey var: '
        '${found.reversed.take(3).map((f) => _short(f.text)).join(' ')} '
        'Hangisini unutayım?',
      );
    }
    final fact = found.single;
    return TaskPlan(
      // "Bunu unut" bambaşka bir şey için de denmiş olabilir.
      confirm: fold(query) == fold(fact.text)
          ? null
          : 'Şunu unutayım mı: ${_ended(fact.text)}',
      run: () => memory.remove(fact.id),
      after: 'Unuttum: ${fact.text}',
      result: 'Unutuldu',
    );
  }

  /// Arkasından gelen cümleyle karışmasın.
  static String _ended(String text) =>
      RegExp(r'[.!?…]$').hasMatch(text) ? text : '$text.';

  static String _short(String text) => text.length <= 90
      ? _ended(text)
      : '${text.substring(0, text.lastIndexOf(' ', 90).clamp(40, 90))}…';

  static ListKind _kind(_Args args) =>
      ListKind.of(args.text('liste')) ??
      (throw const TaskException('Alışveriş listesi mi, iş listesi mi?'));

  Future<TaskPlan> _addToList(_Args args) async {
    final kind = _kind(args);
    final wanted = args.list('ogeler');
    if (wanted.isEmpty) {
      throw const TaskException('Listeye ne yazacağımı anlayamadım.');
    }
    final had = await lists.open(kind);
    final items = [for (final text in wanted) ListItem(kind, text)];
    final fresh = [
      for (final i in items)
        if (!had.any(i.sameAs)) i.text,
    ];
    final old = [
      for (final i in items)
        if (had.any(i.sameAs)) i.text,
    ];
    final said = [
      if (fresh.isNotEmpty)
        '${kind.title} listene ekledim: ${joinWords(fresh)}.',
      if (old.isNotEmpty) '${joinWords(old)} zaten listede.',
    ].join(' ');
    return TaskPlan(run: () => lists.add(items), after: said, result: said);
  }

  Future<TaskPlan> _readList(_Args args) async {
    final kind = _kind(args);
    final items = await lists.open(kind);
    final said = items.isEmpty
        ? '${kind.title} listen boş.'
        : '${kind.title} listende ${items.length} şey var: '
              '${joinWords(items.map((i) => i.text))}.';
    return TaskPlan(after: said, result: said);
  }

  Future<TaskPlan> _finishItems(_Args args) async {
    final (found, missing) = await _findItems(args);
    final left = (await lists.open(_kind(args))).length - found.length;
    final said =
        '${joinWords(found.map((i) => i.text))} tamam. '
        '${left == 0 ? 'Liste bitti!' : 'Geriye $left şey kaldı.'}$missing';
    return TaskPlan(
      run: () => lists.finish(found, now()),
      after: said,
      result: said,
    );
  }

  Future<TaskPlan> _removeItems(_Args args) async {
    final (found, missing) = await _findItems(args);
    final names = joinWords(found.map((i) => i.text));
    final said = 'Listeden çıkardım: $names.$missing';
    return TaskPlan(
      confirm: found.length > 1 ? 'Listeden şunları sileyim mi: $names?' : null,
      run: () => lists.remove(found),
      after: said,
      result: said,
    );
  }

  /// İstenen öğeler ve listede bulunmayanlar için söylenecek cümle.
  Future<(List<ListItem>, String)> _findItems(_Args args) async {
    final kind = _kind(args);
    final open = await lists.open(kind);
    if (open.isEmpty) throw TaskException('${kind.title} listen zaten boş.');
    if (args.flag('hepsi')) return (open, '');
    final wanted = args.list('ogeler');
    if (wanted.isEmpty) {
      throw const TaskException('Listeden hangisini dediğini anlayamadım.');
    }
    final found = <ListItem>{};
    final missing = <String>[];
    for (final name in wanted) {
      final matches = namedItems(name, open, (i) => i.text);
      if (matches.length > 1) {
        throw TaskException(
          '$name için listede ${joinWords(matches.map((i) => i.text))} var. '
          'Hangisi?',
        );
      }
      matches.isEmpty ? missing.add(name) : found.add(matches.single);
    }
    final note = missing.isEmpty ? '' : ' ${joinWords(missing)} listede yok.';
    if (found.isEmpty) throw TaskException(note.trim());
    return (found.toList(), note);
  }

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

final _address = RegExp(
  r'^(hey )?(yako|yakamoz|kanka) | (yako|yakamoz|kanka)$',
);
final _call112 = RegExp(r'^(112|1 1 2|yuz on iki|bir bir iki) ?(yi|i)? ara$');

final _study = RegExp(
  r'^(?:hadi |haydi |bugun |biraz |simdi )*(ingilizce|rusca|almanca)'
  r'(?: dersi| dersine| dersini)? '
  r'(?:calisalim|calisayim|calisalim mi|calis|calismak istiyorum|baslat|basla'
  r'|baslayalim|ac)$',
);

/// Yapay zekaya sormadan yapılan komutlar. Yalnızca sözün tamamı komutsa
/// tanınır; "fırını kapat" veya "112'yi arama" komut değildir.
ToolCall? localCommand(String text) {
  final words = fold(text).replaceAll(_address, '');
  if (_call112.hasMatch(words)) return const ToolCall('ara', {'kisi': '112'});
  if (_study.firstMatch(words) case final match?) {
    return ToolCall('dil_calis', {'dil': match[1]});
  }
  return switch (words) {
    'kapat' => const ToolCall('kapat', {}),
    'kafam karisik' ||
    'kafam cok karisik' ||
    'kafam karisti' => const ToolCall('kafa_topla', {}),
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

  bool flag(String key) => _map[key] == true || _map[key] == 'true';

  List<String> list(String key) => [
    for (final e in switch (_map[key]) {
      final List<dynamic> l => l,
      final String s => s.split(','),
      _ => const <dynamic>[],
    })
      if ('$e'.trim().isNotEmpty) '$e'.trim(),
  ];

  /// Saat dilimi yazılmışsa atılır; model hep yerel saati kasteder.
  DateTime? time(String key) => DateTime.tryParse(
    text(key).replaceFirst(RegExp(r'(Z|[+-]\d\d:?\d\d)$'), ''),
  );
}
