import '../library/language.dart';

enum WordState { right, wrong, missing }

/// Söylenenin cümleyle karşılaştırması. Yalnızca kelimelere bakar; telaffuzu
/// ölçmez.
class Comparison {
  const Comparison(this.words, this.states, this.score);

  /// Cümlenin ekrandaki kelimeleri ve durumları, aynı sırada.
  final List<String> words;
  final List<WordState> states;

  /// Duyulan kelimelerin oranı (0-1).
  final double score;

  List<String> where(bool Function(WordState) test) => [
    for (final (i, s) in states.indexed)
      if (test(s) && plainWord(words[i]).isNotEmpty) words[i],
  ];
}

/// "“Hello,”" -> "hello"
String plainWord(String word) => word
    .toLowerCase()
    .replaceAll(RegExp('[’ʼ`´]'), "'")
    .replaceAll('ё', 'е')
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp(r"^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$", unicode: true), '');

const _numbers = {
  Language.english: [
    'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', //
    'nine', 'ten', 'eleven', 'twelve',
  ],
  Language.russian: [
    'ноль', 'один', 'два', 'три', 'четыре', 'пять', 'шесть', 'семь', //
    'восемь', 'девять', 'десять', 'одиннадцать', 'двенадцать',
  ],
  Language.german: [
    'null', 'eins', 'zwei', 'drei', 'vier', 'fünf', 'sechs', 'sieben', //
    'acht', 'neun', 'zehn', 'elf', 'zwölf',
  ],
};

/// Aynı sözün farklı yazılışları; ses tanıma birini öbürünün yerine yazabilir.
const _same = {
  Language.english: {
    "can't": 'can not',
    'cannot': 'can not',
    "won't": 'will not',
    "shan't": 'shall not',
    "let's": 'let us',
    'gonna': 'going to',
    'wanna': 'want to',
    'gotta': 'got to',
    'ok': 'okay',
    'mr': 'mister',
  },
};
const _endings = {
  Language.english: {
    "n't": ' not',
    "'m": ' am',
    "'re": ' are',
    "'ve": ' have',
    "'ll": ' will',
    "'d": ' would',
    "'s": ' is',
  },
};

List<String> _tokens(String word, Language language) {
  final parts = <String>[];
  for (final part in word.split(RegExp('[-–—]'))) {
    final plain = plainWord(part);
    if (plain.isEmpty) continue;
    final number = int.tryParse(plain);
    final names = _numbers[language]!;
    if (number != null && number >= 0 && number < names.length) {
      parts.add(names[number]);
      continue;
    }
    var full = _same[language]?[plain];
    if (full == null) {
      for (final e
          in (_endings[language] ?? const <String, String>{}).entries) {
        if (plain.endsWith(e.key) && plain.length > e.key.length) {
          full = plain.substring(0, plain.length - e.key.length) + e.value;
          break;
        }
      }
    }
    parts.addAll((full ?? plain).split(' '));
  }
  return parts;
}

/// [cut]: duyulanın sonu yetişmedi; sondaki bir iki eksik kelime kullanıcının
/// hatası sayılmaz.
Comparison compare(
  String sentence,
  String heard,
  Language language, {
  bool cut = false,
}) {
  final words = sentence.split(RegExp(r'\s+')).where((w) => w != '').toList();
  final target = <String>[];
  final owner = <int>[];
  for (final (i, word) in words.indexed) {
    for (final token in _tokens(word, language)) {
      target.add(token);
      owner.add(i);
    }
  }
  final said = [
    for (final word in heard.split(RegExp(r'\s+'))) ..._tokens(word, language),
  ];

  // En uzun ortak sıra: fazladan veya eksik kelime gerisini bozmaz.
  final best = [
    for (var i = 0; i <= target.length; i++) List.filled(said.length + 1, 0),
  ];
  for (var i = target.length - 1; i >= 0; i--) {
    for (var j = said.length - 1; j >= 0; j--) {
      best[i][j] = target[i] == said[j]
          ? best[i + 1][j + 1] + 1
          : best[i + 1][j] > best[i][j + 1]
          ? best[i + 1][j]
          : best[i][j + 1];
    }
  }
  final states = List.filled(words.length, WordState.right);
  var i = 0, j = 0, matched = 0;
  while (i < target.length) {
    // Eşleşmeyen aralık: karşılığında bir şey duyulduysa yanlış, yoksa eksik.
    final gap = <int>[];
    var extra = 0;
    while (i < target.length && (j >= said.length || target[i] != said[j])) {
      if (j < said.length && best[i][j + 1] >= best[i + 1][j]) {
        j++;
        extra++;
      } else {
        gap.add(i++);
      }
    }
    for (final (n, at) in gap.indexed) {
      states[owner[at]] = n < extra ? WordState.wrong : WordState.missing;
    }
    if (i < target.length) {
      matched++;
      i++;
      j++;
    }
  }
  if (cut) {
    final last = states.lastIndexWhere((s) => s != WordState.missing);
    if (last >= 0 && states.length - 1 - last <= 2) {
      states.fillRange(last + 1, states.length, WordState.right);
    }
  }
  return Comparison(
    words,
    states,
    target.isEmpty ? 1 : matched / target.length,
  );
}
