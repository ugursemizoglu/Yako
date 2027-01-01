import 'dart:convert';

/// Materyaldeki bir cümle. Zamanlar milisaniye; düz yazıda null.
class Sentence {
  const Sentence(this.text, {this.from, this.to});

  final String text;
  final int? from;
  final int? to;
}

// --- Harf kodlaması ---

/// Dosya UTF-8, UTF-16 veya dilin eski Windows kodlamasında olabilir.
String decodeText(List<int> bytes, String Function(List<int>) legacy) {
  bool starts(List<int> mark) =>
      bytes.length >= mark.length &&
      mark.indexed.every((m) => bytes[m.$1] == m.$2);
  if (starts(const [0xEF, 0xBB, 0xBF])) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  if (starts(const [0xFF, 0xFE])) return _utf16(bytes.sublist(2), little: true);
  if (starts(const [0xFE, 0xFF])) {
    return _utf16(bytes.sublist(2), little: false);
  }
  // İşaretsiz UTF-16: her iki bayttan biri çoğunlukla sıfırdır.
  final head = bytes.take(400).toList();
  final zeros = head.where((b) => b == 0).length;
  if (zeros > head.length ~/ 5) {
    final odd = [
      for (final (i, b) in head.indexed)
        if (i.isOdd && b == 0) b,
    ].length;
    return _utf16(bytes, little: odd * 2 > zeros);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    // Tek tük bozuk bayt olan UTF-8 dosya eski kodlama sanılmasın.
    final loose = utf8.decode(bytes, allowMalformed: true);
    final broken = '\u{FFFD}'.allMatches(loose).length;
    final fine = loose.runes.where((r) => r > 127).length - broken;
    return fine > broken * 10 ? loose : legacy(bytes);
  }
}

String _utf16(List<int> bytes, {required bool little}) => String.fromCharCodes([
  for (var i = 0; i + 1 < bytes.length; i += 2)
    little ? bytes[i] | bytes[i + 1] << 8 : bytes[i] << 8 | bytes[i + 1],
]);

const _high1252 = '€\u{81}‚ƒ„…†‡ˆ‰Š‹Œ\u{8D}Ž\u{8F}\u{90}‘’“”•–—˜™š›œ\u{9D}žŸ';

String latin1252(List<int> bytes) => String.fromCharCodes([
  for (final b in bytes)
    b >= 0x80 && b < 0xA0 ? _high1252.codeUnitAt(b - 0x80) : b,
]);

const _high1251 =
    'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—\u{98}™љ›њќћџ'
    '\u{A0}ЎўЈ¤Ґ¦§Ё©Є«¬\u{AD}®Ї°±Ііґµ¶·ё№є»јЅѕї';
const _koi8 =
    'юабцдефгхийклмнопярстужвьызшэщчъ'
    'ЮАБЦДЕФГХИЙКЛМНОПЯРСТУЖВЬЫЗШЭЩЧЪ';

/// Windows-1251 veya KOI8-R. Yanlış seçilirse harflerin büyüğü küçüğü yer
/// değiştirir; düzgün metinde küçük harf çoktur.
String cyrillic(List<int> bytes) {
  final windows = String.fromCharCodes([
    for (final b in bytes)
      b < 0x80
          ? b
          : b < 0xC0
          ? _high1251.codeUnitAt(b - 0x80)
          : 0x410 + b - 0xC0,
  ]);
  final koi = String.fromCharCodes([
    for (final b in bytes)
      b < 0x80
          ? b
          : b >= 0xC0
          ? _koi8.codeUnitAt(b - 0xC0)
          : b == 0xA3
          ? 0x451
          : b == 0xB3
          ? 0x401
          : 0x20,
  ]);
  int small(String s) => RegExp('[а-я]').allMatches(s).length;
  return small(koi) > small(windows) ? koi : windows;
}

// --- Altyazı ---

final _times = RegExp(
  r'(\d+):(\d\d):(\d\d)[,.](\d{1,3})\s*-->\s*(\d+):(\d\d):(\d\d)[,.](\d{1,3})',
);

/// Aynı sözün parçası sayılan en uzun sessizlik.
const _pause = 2000;

/// Noktasız altyazıda cümle bundan uzunsa satır başlarından bölünür.
const _longest = 14;

/// Altyazıyı cümlelere ayırır; cümle birkaç satıra yayılabilir ya da bir
/// satırda birkaç cümle olabilir. Altyazı değilse boş liste.
List<Sentence> parseSrt(String source) {
  final blocks = <_Block>[];
  int? lastEnd;
  void add(String text, int from, int to, {required bool fresh}) {
    if (text.isEmpty) return;
    final joins = !fresh && lastEnd != null && from - lastEnd! <= _pause;
    if (!joins) blocks.add(_Block());
    blocks.last.add(text, from, to);
    lastEnd = to;
  }

  final lines = source.replaceAll('\u{FEFF}', '').split(RegExp(r'\r\n|\r|\n'));
  for (var i = 0; i < lines.length; i++) {
    final time = _times.firstMatch(lines[i]);
    if (time == null) continue;
    final from = _ms(time, 1);
    final to = _ms(time, 5);
    final spoken = <String>[];
    while (i + 1 < lines.length &&
        lines[i + 1].trim().isNotEmpty &&
        !_times.hasMatch(lines[i + 1])) {
      i++;
      // Boş satırı eksik dosyada sonraki bölümün numarası.
      if (RegExp(r'^\d+$').hasMatch(lines[i].trim()) &&
          i + 1 < lines.length &&
          _times.hasMatch(lines[i + 1])) {
        break;
      }
      spoken.add(lines[i]);
    }
    if (to <= from) continue;
    // Tireli satırlar ayrı kişilerdir, cümleleri karışmasın.
    final voices = <(String, bool)>[];
    for (final line in spoken) {
      final dash = RegExp(r'^\s*(<[^>]*>)*\s*[-–—]\s*').hasMatch(line);
      if (dash || voices.isEmpty) {
        voices.add((line, dash));
      } else {
        voices.last = ('${voices.last.$1} $line', voices.last.$2);
      }
    }
    final clean = [for (final v in voices) (_clean(v.$1), v.$2)];
    final total = clean.fold(0, (sum, v) => sum + v.$1.length);
    var start = from;
    for (final (text, dash) in clean) {
      if (text.isEmpty) continue;
      final end = start + (to - from) * text.length ~/ total;
      add(text, start, end, fresh: dash);
      start = end;
    }
  }
  return [for (final b in blocks) ...b.sentences()];
}

int _ms(RegExpMatch m, int i) =>
    ((int.parse(m[i]!) * 60 + int.parse(m[i + 1]!)) * 60 +
            int.parse(m[i + 2]!)) *
        1000 +
    int.parse(m[i + 3]!.padRight(3, '0'));

/// Biçim işaretlerini, "[müzik]" gibi açıklamaları ve konuşanın adını atar.
String _clean(String text) => text
    .replaceAll(RegExp(r'<[^>]*>|\{[^}]*\}|\[[^\]]*\]|\([^)]*\)|[♪♫#*]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .replaceFirst(RegExp(r'^[-–—]\s*'), '')
    .replaceFirst(RegExp(r"^\p{Lu}[\p{Lu} .']+:\s*", unicode: true), '')
    .trim();

/// Aralıksız söylenen satırlar ve her harfin yaklaşık zamanı.
class _Block {
  final _text = StringBuffer();
  final _cues = <(int at, int length, int from, int to)>[];

  void add(String text, int from, int to) {
    if (_text.isNotEmpty) _text.write(' ');
    _cues.add((_text.length, text.length, from, to));
    _text.write(text);
  }

  int _time(int index) {
    final cue = _cues.lastWhere((c) => c.$1 <= index, orElse: () => _cues[0]);
    final done = (index - cue.$1).clamp(0, cue.$2);
    return cue.$3 + (cue.$4 - cue.$3) * done ~/ cue.$2;
  }

  List<Sentence> sentences() {
    final text = _text.toString();
    return [
      for (final (start, end) in _spans(text, {for (final c in _cues) c.$1}))
        Sentence(
          text.substring(start, end),
          from: _time(start),
          // Son harf dahil; yoksa sonraki satırın başına kayar.
          to: _time(end - 1) + 80,
        ),
    ];
  }
}

const _short = {
  'mr', 'mrs', 'ms', 'dr', 'st', 'prof', 'vs', 'etc', 'bzw', 'ca', 'nr', //
  'usw', 'им', 'ул', 'г', 'гл',
};

/// Cümlelerin yeri. [cuts] noktasız uzun metnin bölünebileceği yerlerdir.
List<(int, int)> _spans(String text, Set<int> cuts) {
  final spans = <(int, int)>[];
  void add(int from, int to) {
    while (from < to && text[from] == ' ') {
      from++;
    }
    while (to > from && text[to - 1] == ' ') {
      to--;
    }
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(text.substring(from, to))) {
      return;
    }
    int words(int a, int b) => text.substring(a, b).trim().split(' ').length;
    var start = from;
    if (words(from, to) > _longest) {
      final inner = cuts.where((c) => c > from && c < to).toList()..sort();
      for (final (i, cut) in inner.indexed) {
        final next = i + 1 < inner.length ? inner[i + 1] : to;
        if (words(start, next) > _longest) {
          spans.add((start, cut - 1));
          start = cut;
        }
      }
    }
    spans.add((start, to));
  }

  var start = 0;
  final ends = RegExp(
    r'''[.!?…]+["'”’»)]*(?=\s+["'“‘«„¿¡(]*[\p{Lu}\d])''',
    unicode: true,
  );
  for (final end in ends.allMatches(text)) {
    final before = text.substring(start, end.start).split(' ').last;
    final word = before.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
    // "Mr. Smith" ve "J. Smith" bölünmez.
    if (end[0]!.startsWith('.') &&
        (_short.contains(word.toLowerCase()) ||
            (word.length == 1 && word != 'I'))) {
      continue;
    }
    add(start, end.end);
    start = end.end;
  }
  add(start, text.length);
  return spans;
}

/// Düz yazıyı (txt, md) cümlelere ayırır.
List<Sentence> parsePlain(String source) => [
  for (final line
      in source.replaceAll('\u{FEFF}', '').split(RegExp(r'[\r\n]+')))
    if (_clean(line.replaceFirst(RegExp(r'^\s*([#>*+-]+|\d+[.)])\s+'), ''))
        case final text when text.isNotEmpty)
      for (final (from, to) in _spans(text, const {}))
        Sentence(text.substring(from, to)),
];
