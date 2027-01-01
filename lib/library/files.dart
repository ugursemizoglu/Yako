import 'package:flutter/services.dart';

import '../tasks/phone.dart';

class FolderFile {
  const FolderFile(this.name, this.size, this.modified);

  final String name;
  final int size;
  final int modified;
}

/// Kullanıcının eklemek için seçtiği dosya.
class Picked {
  const Picked(this.uri, this.name);

  final String uri;
  final String name;
}

/// "ogrenme" klasörü (bkz. LibraryBridge.kt). [path] onun içindeki alt
/// klasörlerdir; eksikse açılır. Sorun olursa [TaskException] fırlatır.
abstract interface class LibraryFiles {
  /// Klasör seçilmiş ve hâlâ duruyor mu?
  Future<bool> ready();

  /// Vazgeçilirse false.
  Future<bool> pick();
  Future<List<FolderFile>> list(List<String> path);
  Future<Uint8List> read(List<String> path, String name);

  /// PDF'in yazısı; taranmış resimse veya telefon okuyamıyorsa boş.
  Future<String> readPdf(List<String> path, String name);
  Future<void> write(List<String> path, String name, Uint8List bytes);
  Future<List<Picked>> choose();

  /// Aynı adlı dosya varsa ve [replace] değilse hata verir.
  Future<void> copy(
    Picked file,
    List<String> path,
    String name, {
    bool replace = false,
  });
  Future<void> delete(List<String> path, String name);

  /// Ses veya videoyu çalmak için.
  Future<String> uri(List<String> path, String name);
  Future<void> openLink(String url);

  /// Ders sürerken ekran kapanmasın.
  Future<void> awake(bool on);
}

class AndroidLibraryFiles implements LibraryFiles {
  static const _channel = MethodChannel('yako/library');

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args ?? const {});
    } on PlatformException catch (e) {
      throw TaskException(switch (e.code) {
        'exists' => 'Bu adda bir dosya zaten var.',
        'too_big' => 'Bu dosya okuyamayacağım kadar büyük.',
        'no_folder' => 'Öğrenme klasörüne ulaşamadım. Yeniden seçer misin?',
        'no_app' => 'Bunu açacak uygulamayı telefonunda bulamadım.',
        _ => 'Dosyaya ulaşamadım. Telefonda yer var mı?',
      });
    }
  }

  @override
  Future<bool> ready() async => await _call<bool>('ready') ?? false;
  @override
  Future<bool> pick() async => await _call<bool>('pick') ?? false;

  @override
  Future<List<FolderFile>> list(List<String> path) async => [
    for (final item in await _call<List<Object?>>('list', {'path': path}) ?? [])
      if (item case {
        'name': final String name,
        'size': final int size,
        'modified': final int modified,
      })
        FolderFile(name, size, modified),
  ];

  @override
  Future<Uint8List> read(List<String> path, String name) async =>
      (await _call<Uint8List>('read', {'path': path, 'name': name}))!;
  @override
  Future<String> readPdf(List<String> path, String name) async =>
      await _call<String>('readPdf', {'path': path, 'name': name}) ?? '';
  @override
  Future<void> write(List<String> path, String name, Uint8List bytes) =>
      _call<void>('write', {'path': path, 'name': name, 'bytes': bytes});

  @override
  Future<List<Picked>> choose() async => [
    for (final item in await _call<List<Object?>>('choose') ?? [])
      if (item case {'uri': final String uri, 'name': final String name})
        Picked(uri, name),
  ];

  @override
  Future<void> copy(
    Picked file,
    List<String> path,
    String name, {
    bool replace = false,
  }) => _call<void>('copy', {
    'uri': file.uri,
    'path': path,
    'name': name,
    'replace': replace,
  });
  @override
  Future<void> delete(List<String> path, String name) =>
      _call<void>('delete', {'path': path, 'name': name});
  @override
  Future<String> uri(List<String> path, String name) async =>
      (await _call<String>('uri', {'path': path, 'name': name}))!;
  @override
  Future<void> openLink(String url) => _call<void>('openLink', {'url': url});
  @override
  Future<void> awake(bool on) => _call<void>('awake', {'on': on});
}
