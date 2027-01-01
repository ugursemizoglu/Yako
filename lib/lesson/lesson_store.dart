import '../library/language.dart';
import '../notes/store.dart';
import '../tasks/phone.dart';
import 'chat.dart';
import 'compare.dart';
import 'method.dart';
import 'producer.dart';
import 'teaser.dart';

/// Yanlış çıkan veya kullanıcının işaretlediği kelime.
class StudyWord {
  const StudyWord(this.language, this.word, this.sentence, this.box, this.due);

  final Language language;

  /// [plainWord] hali.
  final String word;

  /// Geçtiği cümle; yedekten geldiyse kelimenin kendisi.
  final String sentence;

  /// Kaç kez üst üste doğru bilindi.
  final int box;
  final DateTime due;
}

/// Bir sohbetin Yako'nun yazdığı özeti.
class LessonSummary {
  const LessonSummary(this.at, this.language, this.lines);

  final DateTime at;
  final Language language;
  final List<SummaryLine> lines;
}

/// Derslerin telefonda tutulan kayıtları: kelimeler, kalınan yer, ayarlar.
class LessonStore {
  LessonStore(Store store)
    : _words = JsonFile(store, 'kelimeler', 'Kelime'),
      _places = JsonFile(store, 'dersler', 'Ders'),
      _settings = JsonFile(store, 'ders-ayar', 'Ders ayarı'),
      _made = JsonFile(store, 'cumleler', 'Cümle'),
      _plans = JsonFile(store, 'yontemler', 'Yöntem'),
      _summaries = JsonFile(store, 'ders-ozetleri', 'Ders özeti');

  /// Aralıklı tekrar: doğru bildikçe bu kadar gün sonra yeniden sorulur.
  /// Sonuncudan sonra kelime öğrenilmiş sayılır.
  static const days = [1, 3, 7, 14, 30];

  final JsonFile _words;
  final JsonFile _places;
  final JsonFile _settings;
  final JsonFile _made;
  final JsonFile _plans;
  final JsonFile _summaries;

  // --- Kelimeler ---

  Future<List<StudyWord>> words() => _words.read(
    (item) => StudyWord(
      Language.of(item['dil'])!,
      item['kelime'] as String,
      item['cumle'] as String,
      item['kutu'] as int,
      DateTime.fromMillisecondsSinceEpoch(item['zaman'] as int),
    ),
  );

  Future<List<StudyWord>> due(Language language, DateTime now) async => [
    for (final w in await words())
      if (w.language == language && !w.due.isAfter(now)) w,
  ]..sort((a, b) => a.due.compareTo(b.due));

  static DateTime _in(int days, DateTime now) =>
      DateTime(now.year, now.month, now.day + days);

  /// Yanlış veya yeni kelime: yarından başlayarak sorulur.
  Future<void> learn(
    Language language,
    String word,
    String sentence,
    DateTime now,
  ) => _put(
    StudyWord(language, plainWord(word), sentence, 0, _in(days.first, now)),
  );

  /// Tekrarda doğru bilindi.
  Future<void> knew(StudyWord word, DateTime now) {
    final box = word.box + 1;
    return box >= days.length
        ? forget(word.language, word.word)
        : _put(
            StudyWord(
              word.language,
              word.word,
              word.sentence,
              box,
              _in(days[box], now),
            ),
          );
  }

  Future<void> forget(Language language, String word) async => _save([
    for (final w in await words())
      if (w.language != language || w.word != plainWord(word)) w,
  ]);

  /// Yedekten; zaten olan kelimeye dokunmaz. Eklenen sayısını döndürür.
  Future<int> addMissing(List<StudyWord> wanted) async {
    final all = await words();
    final known = {for (final w in all) (w.language, w.word)};
    final fresh = [
      for (final w in wanted)
        if (known.add((w.language, w.word))) w,
    ];
    if (fresh.isNotEmpty) await _save([...all, ...fresh]);
    return fresh.length;
  }

  Future<void> _put(StudyWord word) async => _save([
    for (final w in await words())
      if (w.language != word.language || w.word != word.word) w,
    word,
  ]);

  Future<void> _save(List<StudyWord> words) => _words.write([
    for (final w in words)
      {
        'dil': w.language.id,
        'kelime': w.word,
        'cumle': w.sentence,
        'kutu': w.box,
        'zaman': w.due.millisecondsSinceEpoch,
      },
  ]);

  // --- Kalınan yer: en son çalışılan dosya sondadır ---

  Future<List<Map<String, dynamic>>> _allPlaces() async {
    try {
      return await _places.read((item) => item);
    } on TaskException {
      return []; // Kaybı önemsiz; baştan başlanır.
    }
  }

  Future<int> place(Language language, String file) async {
    for (final p in await _allPlaces()) {
      if (p
          case {
            'dil': final String l,
            'dosya': final String f,
            'sira': final int at,
          }
          when l == language.id && f == file) {
        return at;
      }
    }
    return 0;
  }

  Future<String?> lastFile(Language language) async => (await _allPlaces())
      .where((p) => p['dil'] == language.id)
      .lastOrNull?['dosya']
      ?.toString();

  Future<void> leave(Language language, String file, int at) async {
    final places = await _allPlaces()
      ..removeWhere((p) => p['dil'] == language.id && p['dosya'] == file)
      ..add({'dil': language.id, 'dosya': file, 'sira': at});
    await _places.write(places);
  }

  // --- Ayar ---

  Future<TeaseLevel> tease() async {
    try {
      final items = await _settings.read((item) => item);
      return TeaseLevel.of(items.firstOrNull?['takilma']);
    } on TaskException {
      return TeaseLevel.low;
    }
  }

  Future<void> setTease(TeaseLevel level) => _settings.write([
    {'takilma': level.id},
  ]);

  // --- Üretilmiş cümleler ---

  /// Çalışılmış cümlelerden bu kadarı, yenisi aynısı olmasın diye tutulur.
  static const mostUsed = 300;

  Future<List<MadeSentence>> made(Language language) async => [
    for (final m in await _allMade())
      if (m.language == language) m,
  ];

  Future<List<MadeSentence>> _allMade() => _made.read(
    (item) => MadeSentence(
      Language.of(item['dil'])!,
      item['kalip'] as String,
      item['cumle'] as String,
      item['anlam'] as String,
      used: item['bitti'] as bool,
    ),
  );

  Future<void> addMade(List<MadeSentence> fresh) async =>
      _saveMade([...await _allMade(), ...fresh]);

  /// Çalışıldı; sıradaki derste yenisi gelir.
  Future<void> useMade(Language language, String text) async => _saveMade([
    for (final m in await _allMade())
      m.language == language && m.text == text
          ? MadeSentence(language, m.chunk, m.text, m.meaning, used: true)
          : m,
  ]);

  Future<void> _saveMade(List<MadeSentence> all) {
    var extra = all.where((m) => m.used).length - mostUsed;
    return _made.write([
      for (final m in all)
        if (!m.used || extra-- <= 0)
          {
            'dil': m.language.id,
            'kalip': m.chunk,
            'cumle': m.text,
            'anlam': m.meaning,
            'bitti': m.used,
          },
    ]);
  }

  // --- Ders özetleri, eskiden yeniye ---

  Future<List<LessonSummary>> summaries() => _summaries.read(
    (item) => LessonSummary(
      DateTime.fromMillisecondsSinceEpoch(item['zaman'] as int),
      Language.of(item['dil'])!,
      [
        for (final l in item['cumleler'] as List<dynamic>)
          ((l as List<dynamic>)[0] as String, l[1] as String),
      ],
    ),
  );

  /// Zaten olanı yeniden eklemez; eklenen sayısını döndürür.
  Future<int> addSummaries(List<LessonSummary> wanted) async {
    final all = await summaries();
    int key(LessonSummary s) => s.at.millisecondsSinceEpoch;
    final known = all.map(key).toSet();
    final fresh = wanted.where((s) => known.add(key(s))).toList();
    if (fresh.isNotEmpty) await _saveSummaries([...all, ...fresh]);
    return fresh.length;
  }

  Future<void> removeSummary(LessonSummary summary) async => _saveSummaries([
    for (final s in await summaries())
      if (s.at != summary.at) s,
  ]);

  Future<void> _saveSummaries(List<LessonSummary> all) => _summaries.write([
    for (final s in all)
      {
        'zaman': s.at.millisecondsSinceEpoch,
        'dil': s.language.id,
        'cumleler': [
          for (final (text, meaning) in s.lines) [text, meaning],
        ],
      },
  ]);

  // --- Dil başına yöntem ve seviye ---

  Future<Map<String, dynamic>> _plan(Language language) async {
    try {
      final all = await _plans.read((item) => item);
      return all.where((p) => p['dil'] == language.id).firstOrNull ?? const {};
    } on TaskException {
      return const {}; // Yeniden seçilir.
    }
  }

  Future<void> _savePlan(Language language, Map<String, Object?> change) async {
    List<Map<String, dynamic>> all;
    try {
      all = await _plans.read((item) => item);
    } on TaskException {
      all = const [];
    }
    final old = await _plan(language);
    await _plans.write([
      for (final p in all)
        if (p['dil'] != language.id) p,
      {...old, 'dil': language.id, ...change},
    ]);
  }

  /// Onaylanan ders akışı; hiç sorulmadıysa null.
  Future<List<Step>?> steps(Language language) async {
    final saved = (await _plan(language))['adimlar'];
    if (saved is! List) return null;
    final steps = [for (final id in saved) ?Step.of(id)];
    return steps.isEmpty ? null : steps;
  }

  Future<void> setSteps(Language language, List<Step> steps) =>
      _savePlan(language, {
        'adimlar': [for (final s in steps) s.id],
      });

  Future<Level> level(Language language) async =>
      Level.of((await _plan(language))['seviye']);

  Future<void> setLevel(Language language, Level level) =>
      _savePlan(language, {'seviye': level.name});
}
