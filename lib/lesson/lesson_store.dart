import '../library/language.dart';
import '../notes/store.dart';
import '../tasks/phone.dart';
import 'compare.dart';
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

/// Derslerin telefonda tutulan kayıtları: kelimeler, kalınan yer, ayarlar.
class LessonStore {
  LessonStore(Store store)
    : _words = JsonFile(store, 'kelimeler', 'Kelime'),
      _places = JsonFile(store, 'dersler', 'Ders'),
      _settings = JsonFile(store, 'ders-ayar', 'Ders ayarı');

  /// Aralıklı tekrar: doğru bildikçe bu kadar gün sonra yeniden sorulur.
  /// Sonuncudan sonra kelime öğrenilmiş sayılır.
  static const days = [1, 3, 7, 14, 30];

  final JsonFile _words;
  final JsonFile _places;
  final JsonFile _settings;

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
}
