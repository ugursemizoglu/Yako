import 'turkish.dart';

/// Hatırlatmanın yinelenmesi. Zamanları telefon hesaplar; [spec] yazılışı
/// Repeat.kt ile aynıdır: "D", "W:1,3", "M:15", "H:120:9:22".
class Repeat {
  const Repeat._(this.spec);

  const Repeat.daily() : this._('D');

  /// [DateTime.weekday] değerleri.
  Repeat.weekly(Iterable<int> days)
    : this._('W:${(days.toSet().toList()..sort()).join(',')}');

  const Repeat.monthly(int day) : this._('M:$day');

  /// Gece susar: yalnızca [from] ile [to] saatleri arasında.
  const Repeat.every(int minutes, {int from = 9, int to = 22})
    : this._('H:$minutes:$from:$to');

  /// Beş kez söylenen hatırlatma bir sonrakiyle çakışmasın.
  static const minMinutes = 15;

  final String spec;

  /// Yazılış bozuksa null.
  static Repeat? parse(String spec) {
    final parts = spec.split(RegExp('[:,]'));
    final numbers = [for (final p in parts.skip(1)) int.tryParse(p) ?? -1];
    final valid = switch ((parts.first, numbers)) {
      ('D', []) => true,
      ('W', [_, ...]) => numbers.every((d) => d >= 1 && d <= 7),
      ('M', [final day]) => day >= 1 && day <= 31,
      ('H', [final minutes, final from, final to]) =>
        minutes >= minMinutes && from >= 0 && from < to && to <= 23,
      _ => false,
    };
    return valid ? Repeat._(spec) : null;
  }

  /// "her gün 09:00", "hafta içi her gün 09:00", "her Salı 09:00",
  /// "her ayın 15. günü 09:00", "2 saatte bir, saat 9 ile 22 arasında"
  String describe(DateTime at) {
    final numbers = [
      for (final p in spec.split(RegExp('[:,]')).skip(1)) int.parse(p),
    ];
    return switch (spec[0]) {
      'D' => 'her gün ${clock(at)}',
      'W' => '${_days(numbers)} ${clock(at)}',
      'M' => 'her ayın ${numbers[0]}. günü ${clock(at)}',
      _ =>
        '${_every(numbers[0])} bir, saat ${numbers[1]} ile ${numbers[2]} '
            'arasında',
    };
  }

  static String _days(List<int> days) => switch (days.join()) {
    '1234567' => 'her gün',
    '12345' => 'hafta içi her gün',
    '67' => 'hafta sonu',
    _ => 'her ${joinWords(days.map((d) => weekdays[d - 1]))}',
  };

  static String _every(int minutes) => minutes % 60 == 0
      ? minutes == 60
            ? 'saatte'
            : '${minutes ~/ 60} saatte'
      : '$minutes dakikada';

  @override
  bool operator ==(Object other) => other is Repeat && other.spec == spec;
  @override
  int get hashCode => spec.hashCode;
}
