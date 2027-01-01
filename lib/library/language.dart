import 'text.dart';

/// Çalışılan dil. Yeni dil eklemek için buraya bir satır yeter.
enum Language {
  english('ingilizce', 'İngilizce', 'en-US', latin1252),
  russian('rusca', 'Rusça', 'ru-RU', cyrillic),
  german('almanca', 'Almanca', 'de-DE', latin1252);

  const Language(this.id, this.title, this.tag, this.legacy);

  /// "ogrenme" içindeki klasörün adı; kayıtlarda da bu kullanılır.
  final String id;
  final String title;

  /// Ses ve dinleme dili.
  final String tag;

  /// UTF-8 olmayan eski dosyaların çözümü.
  final String Function(List<int> bytes) legacy;

  static Language? of(Object? id) =>
      values.where((l) => l.id == id).firstOrNull;
}
