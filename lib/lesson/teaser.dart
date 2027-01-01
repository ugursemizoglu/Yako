import 'dart:math';

import '../library/language.dart';

enum TeaseLevel {
  off('kapali', 'Kapalı', 0),
  low('az', 'Az', 0.35),
  normal('normal', 'Normal', 0.7);

  const TeaseLevel(this.id, this.title, this.chance);

  final String id;
  final String title;
  final double chance;

  static TeaseLevel of(Object? id) =>
      values.where((l) => l.id == id).firstOrNull ?? low;
}

/// Bir ders boyunca takılma ve övgü. Takılma kullanıcıya değil kelimeyedir;
/// ne zaman olacağına yapay zeka değil bu sınıf karar verir.
class Teaser {
  Teaser(this.level, Language language, {Random? random})
    : _random = random ?? Random(),
      _lines = [..._general, ..._own[language]!];

  static const most = 3;

  final TeaseLevel level;
  final Random _random;

  /// Bu derste söylenmemiş olanlar.
  final List<String> _lines;
  int _count = 0;
  bool _justDid = false;
  String? _lastPraise;

  /// "Dalga geçme" dendi.
  bool muted = false;

  /// Her hatada bir kez çağrılır. [repeated]: aynı kelime en az ikinci kez
  /// yanlış çıktı; ilki ses tanımanın hatası olabilir.
  String? onMistake({required bool repeated}) {
    final now =
        !muted &&
        repeated &&
        !_justDid &&
        _count < most &&
        _random.nextDouble() < level.chance;
    _justDid = now;
    if (!now) return null;
    _count++;
    return _lines.removeAt(_random.nextInt(_lines.length));
  }

  /// Kelime düzelince; takılma kapalı olsa da söylenir.
  String praise() {
    final fresh = praises.where((p) => p != _lastPraise).toList();
    return _lastPraise = fresh[_random.nextInt(fresh.length)];
  }

  static const praises = [
    'Oha, bu oldu!',
    'İşte bu be!',
    'Altyazıya gerek kalmadı.',
    'Helal, kelime teslim oldu!',
    'Tertemiz çıktı!',
  ];

  static const _general = [
    'Kanka o kelime sana ne yaptı?',
    'Şapkam düştü, bir daha söyle.',
    'Kelimenin yarısı denizde kaldı, gel çıkaralım.',
    'Duymamış gibi yapıyorum, hadi tekrar.',
    'Bu kelime yolda bir harf düşürmüş galiba.',
    'Kelime akıntıya kapıldı, bir daha atalım.',
    'Martılar bile dönüp baktı, hadi bir daha.',
    'Bu kelime bugün ters tarafından kalkmış.',
  ];

  static const _own = {
    Language.english: [
      'Shakespeare mezarında bir tur döndü.',
      'Bu İngilizce değil ama yeni bir dil bulduk galiba.',
    ],
    Language.russian: [
      'Puşkin kalemini elinden düşürdü.',
      'Bu Rusça değil ama yeni bir dil bulduk galiba.',
    ],
    Language.german: [
      'Goethe gözlüğünü silip bir daha baktı.',
      'Bu Almanca değil ama yeni bir dil bulduk galiba.',
    ],
  };
}
