import '../tasks/turkish.dart';

/// Yako'nun uygulayabildiği çalışma adımları.
enum Step {
  listen('dinle', 'Dinle', 'Cümleleri bir kez yalnızca dinlersin.'),
  chunk('kalip', 'Kalıp', 'Önce kalıbı tek başına tekrar edersin.'),
  shadow('golge', 'Gölgele', 'Cümleyi dinler, aynısını söylersin.'),
  retell(
    'anlat',
    'Dinle ve anlat',
    'Birkaç cümle dinler, kendi cümlelerinle anlatırsın.',
  );

  const Step(this.id, this.title, this.about);

  final String id;
  final String title;
  final String about;

  static Step? of(Object? id) => values.where((s) => s.id == id).firstOrNull;
}

/// Hazır yöntemler.
const readyMethods = {
  'Gölgeleme': [Step.shadow],
  'Kalıp (chunk)': [Step.chunk, Step.shadow],
  'Dinle ve anlat': [Step.shadow, Step.retell],
};

final _clues = {
  // "Dinle-anlat" dinleme adımı sayılmasın diye önce aranır.
  Step.retell: RegExp(
    r'dinle\w*\W{1,3}(?:ve |sonra )?anlat\w*|kendi (?:cumle|kelime)\w*'
    r'|(?<!\w)(?:anlat|ozetle)\w*|retell\w*|summari[sz]e\w*|feynman',
  ),
  Step.shadow: RegExp(
    r'golgele\w*|shadow\w*|(?:sesli|yuksek sesle) (?:tekrar|oku)\w*'
    r'|tekrar et\w*|tekrarla\w*',
  ),
  Step.chunk: RegExp(r'chunk\w*|kalip\w*|(?:soz|kelime) obe\w*'),
  Step.listen: RegExp(r'(?<!\w)dinle\w*|(?<!\w)listen\w*'),
};

/// Yöntem yazısındaki adımlar, geçtikleri sırada. Yazı komut sayılmaz; yalnızca
/// bilinen adımlar aranır ve telefondan çıkmaz.
List<Step> readMethod(String text) {
  var rest = fold(text);
  final at = <Step, int>{};
  for (final MapEntry(key: step, value: clue) in _clues.entries) {
    final first = clue.firstMatch(rest);
    if (first == null) continue;
    at[step] = first.start;
    rest = rest.replaceAllMapped(clue, (m) => ' ' * m[0]!.length);
  }
  return at.keys.toList()..sort((a, b) => at[a]!.compareTo(at[b]!));
}
