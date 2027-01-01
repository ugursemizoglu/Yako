import '../lesson/compare.dart';
import 'language.dart';
import 'text.dart';

/// Bir dosyadan çıkan kalıplar ve kelimeler; sık geçen önce.
class Phrases {
  const Phrases(this.file, this.chunks, this.words);

  final String file;
  final List<String> chunks;
  final List<String> words;
}

const _mostChunks = 120;
const _mostWords = 60;

/// Kullanıcının kendi listesinden alınan en çok satır.
const _mostListed = 2000;

/// Kalıbın tek başına kuramayacağı kelimeler.
const _small = {
  Language.english: {
    'a', 'an', 'the', 'i', 'you', 'he', 'she', 'it', 'we', 'they', 'me', //
    'him', 'her', 'us', 'them', 'my', 'your', 'his', 'its', 'our', 'their',
    'this', 'that', 'these', 'those', 'am', 'is', 'are', 'was', 'were', 'be',
    'been', 'do', 'does', 'did', 'and', 'or', 'but', 'so', 'if', 'of', 'to',
    'in', 'on', 'at', 'for', 'with', 'from', 'by', 'as', 'not', 'no', 'yes',
    'oh', 'there', 'here', 'what', 'who', "it's", "i'm", "don't", "that's",
    'very', 'just', 'well', 'okay', 'ok',
  },
  Language.russian: {
    'и', 'а', 'но', 'или', 'я', 'ты', 'он', 'она', 'оно', 'мы', 'вы', 'они', //
    'меня', 'тебя', 'его', 'ее', 'нас', 'вас', 'их', 'мне', 'тебе', 'ему',
    'ей', 'нам', 'вам', 'им', 'мой', 'моя', 'твой', 'это', 'этот', 'эта',
    'то', 'тот', 'в', 'во', 'на', 'с', 'со', 'к', 'по', 'из', 'от', 'за',
    'о', 'об', 'у', 'для', 'не', 'ни', 'да', 'нет', 'что', 'как', 'кто',
    'же', 'бы', 'ли', 'ну', 'вот', 'там', 'тут', 'так', 'был', 'была',
  },
  Language.german: {
    'der', 'die', 'das', 'den', 'dem', 'des', 'ein', 'eine', 'einen', //
    'einem', 'einer', 'ich', 'du', 'er', 'sie', 'es', 'wir', 'ihr', 'mich',
    'dich', 'ihn', 'uns', 'euch', 'mir', 'dir', 'ihm', 'mein', 'meine',
    'dein', 'sein', 'seine', 'und', 'oder', 'aber', 'ist', 'sind', 'bin',
    'bist', 'war', 'waren', 'in', 'im', 'an', 'am', 'auf', 'mit', 'von',
    'zu', 'zum', 'zur', 'für', 'aus', 'bei', 'nicht', 'kein', 'ja', 'nein',
    'so', 'da', 'was', 'wer', 'wie', 'dass', 'auch',
  },
};

/// Kalıp bunlarla bitemez: "look for" olur, "look at the" yarım kalır.
const _dangling = {
  Language.english: {
    'a', 'an', 'the', 'my', 'your', 'his', 'her', 'its', 'our', 'their', //
    'and', 'or', 'but', 'of', 'if', 'so', 'i', 'he', 'she', 'we', 'they',
    'is', 'are', 'was', 'were', 'very', "i'm", "it's",
  },
  Language.russian: {
    'и', 'а', 'но', 'или', 'в', 'во', 'на', 'с', 'со', 'к', 'по', 'из', //
    'от', 'за', 'о', 'об', 'у', 'для', 'не', 'ни', 'что', 'как', 'я', 'ты',
    'мой', 'моя', 'твой', 'этот', 'эта',
  },
  Language.german: {
    'der', 'die', 'das', 'den', 'dem', 'des', 'ein', 'eine', 'einen', //
    'einem', 'einer', 'mein', 'meine', 'dein', 'sein', 'seine', 'und',
    'oder', 'aber', 'ich', 'du', 'er', 'wir', 'im', 'in', 'am', 'mit',
    'von', 'zu', 'zum', 'zur', 'für', 'dass', 'ist', 'sind',
  },
};
const _joining = {
  'and', 'or', 'but', 'of', 'than', 'и', 'а', 'но', 'или', 'же', 'бы', //
  'ли', 'und', 'oder', 'aber', 'dass',
};

/// Kelime listelerinde çevirinin başladığı yeri bulmak için.
final _turkishLetter = RegExp('[ğşıİĞŞ]');
const _turkishWords = {
  'bir', 'bu', 've', 'ile', 'için', 'gibi', 'olmak', 'etmek', 'yapmak', //
  'gitmek', 'istemek', 'çok', 'daha', 'ne', 'değil', 'var', 'yok', 'ben',
  'sen', 'biz', 'kadar', 'sonra', 'önce', 'zaman', 'vermek', 'almak',
};

bool isSmallWord(String plain, Language language) =>
    _small[language]!.contains(plain);

/// [subtitle] değilse dosya bir kelime veya kalıp listesi de olabilir.
Phrases extractPhrases(
  String file,
  String text,
  Language language, {
  required bool subtitle,
}) {
  if (!subtitle) {
    final list = _fromList(file, text, language);
    if (list != null) return list;
  }
  return _fromSentences(file, [
    for (final s in subtitle ? parseSrt(text) : parsePlain(text)) s.text,
  ], language);
}

/// "12. look for ... = aramak": karşılığı yazılmış satır. İki nokta yalnızca
/// numaralı satırda sayılır; başlıklarda da geçer.
final _gloss = RegExp(
  r'^(?=.*(?:=|→|\t|\s[-–—]\s)|\d+\s*[.)].*:)(.+?)\s*(?:=|→|\t|\s[-–—]\s|:)\s*\S',
);

/// Karşılıklı satırlar varsa yalnızca onlar alınır; aradaki örnek cümleler ve
/// açıklamalar liste değildir. Yoksa satırların çoğu kısaysa liste sayılır: "1. look for - aramak".
Phrases? _fromList(String file, String text, Language language) {
  final lines = [
    for (final l in text.split(RegExp(r'[\r\n]+')))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  final glossed = [
    for (final l in lines)
      if (_gloss.firstMatch(l) case final m?) m[1]!,
  ];
  if (glossed.length >= 3 && glossed.length >= lines.length * 0.25) {
    return _listed(file, glossed, language);
  }
  int count(String s) => s.split(RegExp(r'\s+')).length;
  final short = lines.where((l) => count(l) <= 9).length;
  final ended = lines.where((l) => RegExp(r'[.!?…]$').hasMatch(l)).length;
  if (lines.length < 3 ||
      short < lines.length * 0.7 ||
      ended > lines.length * 0.5) {
    return null;
  }
  return _listed(file, lines, language);
}

Phrases? _listed(String file, List<String> lines, Language language) {
  final chunks = <String>{};
  final words = <String>{};
  for (final line in lines) {
    final entry = _entry(line, language);
    if (entry == null) continue;
    (entry.contains(' ') ? chunks : words).add(entry);
  }
  if (chunks.length + words.length < 3) return null;
  return Phrases(
    file,
    chunks.take(_mostListed).toList(),
    words.take(_mostListed).toList(),
  );
}

/// İngilizcede "I" hep büyüktür.
String bigI(String text) =>
    text.replaceAllMapped(RegExp(r"(?<![\w'’])i(?![\w-])"), (_) => 'I');

/// Almancada büyük harf ve ß yazımın parçasıdır; öbürlerinde küçük harf yeter.
String _written(String raw, Language language) => language == Language.german
    ? raw.replaceAll(
        RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true),
        '',
      )
    : language == Language.english
    ? bigI(plainWord(raw))
    : plainWord(raw);

/// Satırın çalışılan dildeki başı; yoksa null.
String? _entry(String line, Language language) {
  final part = line
      .replaceFirst(RegExp(r'^[\s•·*▪●–-]*(\d+\s*[.)-]?\s*)?'), '')
      // "I'm (just) about to ..."
      .replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' ')
      .replaceFirst(RegExp(r'[\s.…]+$'), '')
      .split(RegExp(r'\s[-–—=→]+\s|\s*[:;=→|\t(\[/]\s*|\s{3,}'))
      .first;
  // "as ... as" bitişik bir kalıp değil.
  if (part.contains(RegExp(r'…|\.\.'))) return null;
  final kept = <String>[];
  for (final raw in part.split(RegExp(r'\s+'))) {
    final plain = plainWord(raw);
    if (plain.isEmpty) continue;
    if (_turkishLetter.hasMatch(raw) ||
        _turkishWords.contains(plain) ||
        (kept.isNotEmpty &&
            (RegExp(r'm[ae]k$').hasMatch(plain) || !_fits(plain, language)))) {
      break;
    }
    if (!_fits(plain, language)) return null;
    kept.add(_written(raw, language));
  }
  if (kept.isEmpty || kept.length > 6) return null;
  return kept.length == 1 && isSmallWord(plainWord(kept.single), language)
      ? null
      : kept.join(' ');
}

bool _fits(String word, Language language) => RegExp(switch (language) {
  Language.russian => r"^[а-я'-]+$",
  Language.english => r"^[a-zéï'-]+$",
  Language.german => r"^[a-zäöüé'-]+$",
}).hasMatch(word);

Phrases _fromSentences(String file, List<String> sentences, Language language) {
  final counts = <String, int>{};
  final words = <String, int>{};
  final names = <String>{};
  final common = <String>{};
  final small = _small[language]!;
  final dangling = _dangling[language]!;
  final runs = <List<String>>[];

  /// Kelimenin cümle ortasındaki yazılışı.
  final written = <String, String>{};
  for (final sentence in sentences) {
    // Kalıp noktalamayı aşmaz.
    for (final (i, part)
        in sentence
            .split(RegExp(r'[.,!?…;:"“”«»()\[\]]+|\s[-–—]+\s'))
            .indexed) {
      final run = <String>[];
      for (final (j, raw) in part.trim().split(RegExp(r'\s+')).indexed) {
        final plain = plainWord(raw);
        if (plain.isEmpty) continue;
        run.add(plain);
        if (i > 0 || j > 0) written[plain] ??= _written(raw, language);
        final upper = raw != raw.toLowerCase();
        // Cümle başındaki büyük harf bir şey söylemez; Almancada adlar büyük.
        if (!upper) {
          common.add(plain);
        } else if ((i > 0 || j > 0) &&
            language != Language.german &&
            !small.contains(plain) &&
            !plain.startsWith("i'")) {
          names.add(plain);
        }
      }
      runs.add(run);
    }
  }
  names.removeAll(common);
  bool usable(String w) => _fits(w, language) && !names.contains(w);
  for (final run in runs) {
    for (final w in run) {
      if (usable(w) && !small.contains(w) && w.length > 2) {
        words[w] = (words[w] ?? 0) + 1;
      }
    }
    for (var start = 0; start < run.length; start++) {
      for (var size = 2; size <= 5 && start + size <= run.length; size++) {
        final gram = run.sublist(start, start + size);
        if (!gram.every(usable) ||
            _joining.contains(gram.first) ||
            dangling.contains(gram.last) ||
            // "the dog", "we have" tek başına kalıp sayılmaz.
            (size == 2 && small.contains(gram.first)) ||
            gram.every(small.contains)) {
          continue;
        }
        final key = gram.join(' ');
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
  }

  // Aynı sıklıkta daha uzunu varsa kısası onun parçasıdır.
  List<String> best(bool Function(int) wanted) {
    final found = counts.entries.where((e) => wanted(e.value)).toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : b.key.length.compareTo(a.key.length);
      });
    final kept = <MapEntry<String, int>>[];
    for (final e in found) {
      if (kept.length == _mostChunks) break;
      if (!kept.any(
        (k) => k.value == e.value && ' ${k.key} '.contains(' ${e.key} '),
      )) {
        kept.add(e);
      }
    }
    return [for (final e in kept) e.key];
  }

  final often = best((n) => n > 1);
  // Kısa dosyada tekrar az olur; iki üç kelimelik tekler de alınır.
  final once = often.length >= 15
      ? const <String>[]
      : (best((n) => n == 1)
            .where((c) => c.split(' ').length <= 4)
            .take(40 - often.length)
            .toList());
  final ranked = words.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  String write(String plain) => plain
      .split(' ')
      .map((w) => written[w] ?? _written(w, language))
      .join(' ');
  return Phrases(file, [...often, ...once].map(write).toList(), [
    for (final w in ranked.take(_mostWords)) write(w.key),
  ]);
}
