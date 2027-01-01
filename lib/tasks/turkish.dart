const _months = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', //
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];

/// Pazartesiden başlar ([DateTime.weekday] - 1).
const weekdays = [
  'Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', //
  'Pazar',
];

String clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "31 Aralık Perşembe"
String describeDate(DateTime t) =>
    '${t.day} ${_months[t.month - 1]} ${weekdays[t.weekday - 1]}';

/// "dün 20:15", "bugün 18:30", "yarın 09:00", "5 Ocak Salı 09:00"
String describeTime(DateTime t, DateTime now) {
  // Yaz saati geçişinden etkilenmemek için günler UTC'de sayılır.
  final days = DateTime.utc(
    t.year,
    t.month,
    t.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final day = switch (days) {
    -1 => 'dün',
    0 => 'bugün',
    1 => 'yarın',
    _ => t.year == now.year ? describeDate(t) : '${describeDate(t)} ${t.year}',
  };
  return '$day ${clock(t)}';
}

/// Karşılaştırma için sadeleştirir: "Çiğdem IŞIK" -> "cigdem isik".
String fold(String text) {
  const from = 'çğıöşüâîû';
  const to = 'cgiosuaiu';
  final lower = text
      .replaceAll('İ', 'i')
      .replaceAll('I', 'ı')
      .toLowerCase()
      .split('')
      .map((c) => from.contains(c) ? to[from.indexOf(c)] : c)
      .join();
  return lower.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();
}

/// Adı [query] ile en iyi eşleşenler; hiçbiri uymazsa boş liste.
List<T> bestMatches<T>(
  String query,
  Iterable<T> items,
  String Function(T) nameOf,
) {
  final wanted = fold(query);
  if (wanted.isEmpty) return [];
  final words = wanted.split(' ');

  int score(String name) {
    final folded = fold(name);
    if (folded.isEmpty) return 0;
    if (folded == wanted) return 4;
    final parts = folded.split(' ');
    if (words.every(parts.contains)) return 3;
    if (words.every((w) => parts.any((p) => p.startsWith(w)))) return 2;
    // "annemi" -> "Anne", "you tube" -> "YouTube"
    bool isSuffixed(String w, String p) =>
        p.length >= 3 && w.startsWith(p) && w.length - p.length <= 3;
    if (parts.length == words.length &&
        words.indexed.every((e) => isSuffixed(e.$2, parts[e.$1]))) {
      return 1;
    }
    return folded.replaceAll(' ', '') == wanted.replaceAll(' ', '') ? 3 : 0;
  }

  var best = 1;
  final found = <T>[];
  for (final item in items) {
    final s = score(nameOf(item));
    if (s < best) continue;
    if (s > best) found.clear();
    best = s;
    found.add(item);
  }
  return found;
}

/// Metni [query] ile en çok uyuşanlar. Ekler farklı olabilir: "su içmeyi" ile
/// "su iç", "ekmeği" ile "ekmek al" uyuşur.
List<T> similarTexts<T>(
  String query,
  Iterable<T> items,
  String Function(T) textOf,
) {
  final words = fold(query)
      .split(' ')
      .where((w) => w.isNotEmpty && !w.startsWith('hatirlat'))
      .toList();
  if (words.isEmpty) return [];
  final wanted = words.join(' ');
  final exact = [
    for (final item in items)
      if (' ${fold(textOf(item))}'.contains(' $wanted')) item,
  ];
  if (exact.isNotEmpty) return exact;

  // Kısa sözler ("su", "süt") karışmasın diye en az üç harf ortak olmalı.
  bool sameStem(String a, String b) =>
      a == b ||
      (a.length > 2 &&
          b.length > 2 &&
          a.startsWith(b.substring(0, 3)) &&
          (a.length < 5 || b.length < 5 || a.startsWith(b.substring(0, 4))));

  // Sözün en az yarısı uyuşmalı.
  var best = (words.length + 1) ~/ 2;
  final found = <T>[];
  for (final item in items) {
    final parts = fold(textOf(item)).split(' ');
    final score = words.where((w) => parts.any((p) => sameStem(w, p))).length;
    if (score < best) continue;
    if (score > best) found.clear();
    best = score;
    found.add(item);
  }
  return found;
}

/// Onay sorusuna verilen cevap: evet, hayır veya anlaşılmadı (null).
bool? parseConsent(String text) {
  const no = {
    'hayir', 'yok', 'vazgec', 'vazgectim', 'iptal', 'dur', 'olmaz', //
    'istemiyorum', 'arama', 'aramayalim', 'gonderme', 'yazma', 'bosver',
    'sakin', 'degil', 'bekle', 'yanlis',
  };
  const yes = {
    'evet', 'olur', 'tamam', 'onayla', 'onayliyorum', 'ara', 'gonder', //
    'yaz', 'tabii', 'tabi', 'aynen', 'elbette',
  };
  final words = fold(text).split(' ').toSet();
  // Şüphede kalınca hayır kazanır.
  if (words.any(no.contains)) return false;
  return words.any(yes.contains) ? true : null;
}

/// Sorulan bir soruya verilen cevap.
enum Answer { yes, no, cancel }

/// "Ücretli mi, ücretsiz mi?" sorusunda ücretli [Answer.yes], ücretsiz
/// [Answer.no] demektir; anlaşılmazsa null.
Answer? parseToll(String text) {
  final folded = fold(text);
  final words = folded.split(' ');
  bool any(List<String> starts) =>
      words.any((w) => starts.any((s) => w.startsWith(s)));

  if (any(['vazgec', 'iptal', 'bosver', 'gitmiyor'])) {
    return Answer.cancel;
  }
  // Fark etmiyorsa haritanın en hızlı bulduğu yol; o da ücretli olabilir.
  if (folded.contains('fark etme') || any(['farketme', 'hizli', 'cabuk'])) {
    return Answer.yes;
  }
  final free = any(['ucretsiz', 'parasiz', 'bedava']);
  final paid = any(['ucretli', 'parali']);
  if (free == paid) return null;
  final not = any(['olmasin', 'degil', 'istemi', 'girme']);
  return (not ? free : paid) ? Answer.yes : Answer.no;
}

/// Çalan hatırlatmaya cevap: "tamam" [Answer.yes], "ertele" [Answer.no].
Answer? parseReminder(String text) {
  const done = {
    'tamam', 'tamamdir', 'evet', 'olur', 'yaptim', 'aldim', 'ictim', //
    'hallettim',
  };
  final words = fold(text).split(' ');
  // İkisi birden denirse ertele kazanır; hatırlatma kaybolmasın.
  if (words.any((w) => w.startsWith('ertele') || w == 'sonra')) {
    return Answer.no;
  }
  if (words.any(const {'degil', 'hayir'}.contains)) return null;
  return words.any(done.contains) ? Answer.yes : null;
}

/// WhatsApp'ın istediği ülke kodlu numara: "0532 123 45 67" -> "905321234567".
String internationalNumber(String number) {
  final digits = number.replaceAll(RegExp(r'\D'), '');
  if (number.trim().startsWith('+')) return digits;
  if (digits.startsWith('00')) return digits.substring(2);
  if (digits.startsWith('0')) return '90${digits.substring(1)}';
  return digits.length == 10 ? '90$digits' : digits;
}
