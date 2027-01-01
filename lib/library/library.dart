import 'dart:convert';

import '../notes/store.dart';
import '../tasks/phone.dart';
import 'files.dart';
import 'language.dart';
import 'text.dart';

enum Shelf {
  material('materyal', 'Materyal'),
  method('yontem', 'Yöntem');

  const Shelf(this.id, this.title);

  /// Klasörün adı.
  final String id;
  final String title;
}

enum FileState {
  ready('hazır'),
  noSubtitle('altyazısı yok'),
  noVideo('videosu yok, sesi ben okurum'),
  unreadable('okunamadı'),
  later('Dil 2\'de kullanılacak');

  const FileState(this.label);
  final String label;
}

/// Listedeki bir dosya veya linkler.txt içindeki bir link.
class LibraryItem {
  const LibraryItem(
    this.name,
    this.state, {
    this.url,
    this.text,
    this.media,
    this.count = 0,
  });

  final String name;
  final FileState state;

  /// Yalnızca linklerde.
  final String? url;

  /// Dersin cümlelerinin okunacağı dosya; ders yapılamıyorsa null.
  final String? text;

  /// Cümlelerin çalınacağı ses veya video; yoksa telefonun sesi okur.
  final String? media;

  /// Cümle sayısı.
  final int count;
}

/// "ogrenme" klasöründeki dosyalar. Dosyalar telefondan çıkmaz.
class Library {
  Library(this.files, Store store)
    : _cache = JsonFile(store, 'kutuphane', 'Kütüphane');

  static const links = 'linkler.txt';
  static const _plain = {'txt', 'md'};
  static const _media = {
    'mp3', 'm4a', 'aac', 'ogg', 'opus', 'wav', 'flac', //
    'mp4', 'm4v', 'mkv', 'webm', 'mov', '3gp',
  };

  final LibraryFiles files;

  /// Okunmuş dosyaların cümle sayıları; değişmeyen dosya yeniden okunmaz.
  final JsonFile _cache;

  static List<String> _path(Language language, Shelf shelf) => [
    language.id,
    shelf.id,
  ];

  static String _extension(String name) =>
      name.contains('.') ? name.split('.').last.toLowerCase() : '';

  static String _base(String name) =>
      (name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name)
          .toLowerCase();

  /// "film.mp4" ile "film.srt" veya "film.en.srt" birbirinindir.
  static bool _paired(String subtitle, String media) =>
      _base(subtitle) == media || _base(subtitle).startsWith('$media.');

  /// Bu rafa konabilecek bir dosya mı?
  static bool accepts(Shelf shelf, String name) {
    final type = _extension(name);
    return type == 'pdf' ||
        _plain.contains(type) ||
        (shelf == Shelf.material && (type == 'srt' || _media.contains(type)));
  }

  /// İki rafı da okur; eksik klasörleri açar.
  Future<Map<Shelf, List<LibraryItem>>> scan(Language language) async => {
    Shelf.material: await _materials(language),
    Shelf.method: [
      for (final f in _sorted(await files.list(_path(language, Shelf.method))))
        LibraryItem(
          f.name,
          f.size > 0 && accepts(Shelf.method, f.name)
              ? FileState.later
              : FileState.unreadable,
        ),
    ],
  };

  /// README.md örnek klasörün açıklamasıdır, ders dosyası değil.
  static List<FolderFile> _sorted(List<FolderFile> list) => list
    ..removeWhere((f) => f.name.toLowerCase() == 'readme.md')
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  Future<List<LibraryItem>> _materials(Language language) async {
    final found = _sorted(await files.list(_path(language, Shelf.material)));
    final counts = await _counts(language, found);
    bool usable(FolderFile f) => (counts[f.name] ?? 0) > 0;
    final subtitles = [
      for (final f in found)
        if (_extension(f.name) == 'srt' && usable(f)) f.name,
    ];
    final media = [
      for (final f in found)
        if (_media.contains(_extension(f.name)) && f.size > 0) f.name,
    ];
    String? subtitleOf(String base) =>
        subtitles.where((s) => _paired(s, base)).firstOrNull;
    String? mediaOf(String subtitle) =>
        media.where((m) => _paired(subtitle, _base(m))).firstOrNull;

    LibraryItem item(FolderFile f) {
      final type = _extension(f.name);
      final count = counts[f.name] ?? 0;
      if (f.size == 0) return LibraryItem(f.name, FileState.unreadable);
      if (type == 'pdf') return LibraryItem(f.name, FileState.later);
      if (_media.contains(type)) {
        final text = subtitleOf(_base(f.name));
        return text == null
            ? LibraryItem(f.name, FileState.noSubtitle)
            : LibraryItem(
                f.name,
                FileState.ready,
                text: text,
                media: f.name,
                count: counts[text]!,
              );
      }
      if (count == 0) return LibraryItem(f.name, FileState.unreadable);
      final sound = type == 'srt' ? mediaOf(f.name) : null;
      return LibraryItem(
        f.name,
        type == 'srt' && sound == null ? FileState.noVideo : FileState.ready,
        text: f.name,
        media: sound,
        count: count,
      );
    }

    return [
      for (final f in found)
        if (f.name.toLowerCase() != links) item(f),
      for (final (name, url) in await _links(language, found))
        // Link yalnızca videoyu açar; ders altyazının kendisinden yapılır.
        LibraryItem(
          name,
          subtitleOf(name.toLowerCase()) == null
              ? FileState.noSubtitle
              : FileState.ready,
          url: url,
        ),
    ];
  }

  Future<Map<String, int>> _counts(
    Language language,
    List<FolderFile> found,
  ) async {
    List<Map<String, dynamic>> old;
    try {
      old = await _cache.read((item) => item);
    } on TaskException {
      old = const []; // Yeniden hesaplanabilir.
    }
    Map<String, Object?> key(FolderFile f) => {
      'dil': language.id,
      'ad': f.name,
      'boy': f.size,
      'zaman': f.modified,
    };
    final counts = <String, int>{};
    final fresh = <Map<String, Object?>>[];
    var changed = false;
    for (final f in found) {
      final type = _extension(f.name);
      if (type != 'srt' && !_plain.contains(type)) continue;
      if (f.name.toLowerCase() == links) continue;
      final known = old
          .where((o) => key(f).entries.every((e) => o[e.key] == e.value))
          .firstOrNull;
      int count;
      if (known case {'cumle': final int saved}) {
        count = saved;
      } else {
        changed = true;
        try {
          count = (await sentences(language, f.name)).length;
        } on TaskException {
          count = 0;
        }
      }
      counts[f.name] = count;
      fresh.add({...key(f), 'cumle': count});
    }
    final others = old.where((o) => o['dil'] != language.id);
    if (changed || others.length + fresh.length != old.length) {
      try {
        await _cache.write([...others, ...fresh]);
      } on TaskException {
        // Sonraki açılışta yeniden okunur.
      }
    }
    return counts;
  }

  Future<List<Sentence>> sentences(Language language, String name) async {
    final text = decodeText(
      await files.read(_path(language, Shelf.material), name),
      language.legacy,
    );
    return _extension(name) == 'srt' ? parseSrt(text) : parsePlain(text);
  }

  Future<String> mediaUri(Language language, String name) =>
      files.uri(_path(language, Shelf.material), name);

  Future<bool> has(Language language, Shelf shelf, String name) async =>
      (await files.list(_path(language, shelf)))
          .any((f) => f.name.toLowerCase() == name.toLowerCase());

  Future<void> add(
    Language language,
    Shelf shelf,
    Picked file, {
    bool replace = false,
  }) => files.copy(file, _path(language, shelf), file.name, replace: replace);

  Future<void> delete(Language language, Shelf shelf, LibraryItem item) async {
    final path = _path(language, shelf);
    if (item.url == null) return files.delete(path, item.name);
    final text = await _linkText(language, await files.list(path));
    final kept = [
      for (final line in const LineSplitter().convert(text))
        if (_link(line) != (item.name, item.url)) line,
    ];
    await files.write(path, links, utf8.encode('${kept.join('\n')}\n'));
  }

  // --- linkler.txt: her satır "ad | adres" ---

  Future<void> addLink(Language language, String name, String url) async {
    final path = _path(language, Shelf.material);
    final clean = name.replaceAll(RegExp(r'[|\s]+'), ' ').trim();
    final link = _link('$clean | ${url.trim()}');
    if (link == null) {
      throw const TaskException('Bu bir link değil. https ile başlamalı.');
    }
    final found = await files.list(path);
    final text = await _linkText(language, found);
    if ((await _links(language, found)).any((l) => l.$2 == link.$2)) {
      throw const TaskException('Bu link zaten ekli.');
    }
    final start = text.isEmpty || text.endsWith('\n') ? text : '$text\n';
    await files.write(
      path,
      links,
      utf8.encode('$start${clean.isEmpty ? '' : '$clean | '}${link.$2}\n'),
    );
  }

  Future<String> _linkText(Language language, List<FolderFile> found) async {
    final file = found.where((f) => f.name.toLowerCase() == links).firstOrNull;
    return file == null
        ? ''
        : decodeText(
            await files.read(_path(language, Shelf.material), file.name),
            language.legacy,
          );
  }

  Future<List<(String, String)>> _links(
    Language language,
    List<FolderFile> found,
  ) async => [
    for (final line in const LineSplitter().convert(
      await _linkText(language, found),
    ))
      ?_link(line),
  ];

  static (String, String)? _link(String line) {
    final at = line.lastIndexOf('|');
    final url = line.substring(at + 1).trim();
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        url.contains(RegExp(r'\s'))) {
      return null;
    }
    final name = at < 0 ? '' : line.substring(0, at).trim();
    return (name.isEmpty ? url : name, url);
  }
}
