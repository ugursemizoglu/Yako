import 'dart:convert';
import 'dart:typed_data';

import 'package:yako/library/files.dart';
import 'package:yako/tasks/phone.dart';

/// Bellekteki "ogrenme" klasörü. Anahtarlar "ingilizce/materyal/film.srt".
class FakeFolder implements LibraryFiles {
  final files = <String, Uint8List>{};
  final reads = <String>[];
  final opened = <String>[];
  List<Picked> picks = const [];
  Map<String, Uint8List> sources = {};
  bool chosen = true;
  bool isAwake = false;

  static String _key(List<String> path, String name) =>
      '${path.join('/')}/$name';

  @override
  Future<bool> ready() async => chosen;
  @override
  Future<bool> pick() async => chosen = true;
  @override
  Future<List<FolderFile>> list(List<String> path) async => [
    for (final e in files.entries)
      if (e.key.startsWith('${path.join('/')}/'))
        FolderFile(e.key.split('/').last, e.value.length, e.value.hashCode),
  ];
  @override
  Future<Uint8List> read(List<String> path, String name) async {
    reads.add(name);
    return files[_key(path, name)] ??
        (throw const TaskException('Dosyaya ulaşamadım.'));
  }

  @override
  Future<String> readPdf(List<String> path, String name) async =>
      utf8.decode(await read(path, name));

  @override
  Future<void> write(List<String> path, String name, Uint8List bytes) async =>
      files[_key(path, name)] = bytes;
  @override
  Future<List<Picked>> choose() async => picks;
  @override
  Future<void> copy(
    Picked file,
    List<String> path,
    String name, {
    bool replace = false,
  }) async {
    if (!replace && files.containsKey(_key(path, name))) {
      throw const TaskException('Bu adda bir dosya zaten var.');
    }
    files[_key(path, name)] = sources[file.uri]!;
  }

  @override
  Future<void> delete(List<String> path, String name) async =>
      files.remove(_key(path, name));
  @override
  Future<String> uri(List<String> path, String name) async =>
      'content://${_key(path, name)}';
  @override
  Future<void> openLink(String url) async => opened.add(url);
  @override
  Future<void> awake(bool on) async => isAwake = on;
}
