import 'package:flutter/services.dart';

/// Kullanıcının seçtiği yere dosya yazar, seçtiği dosyayı okur (bkz.
/// FileBridge.kt). Telefondaki başka dosyalara erişimi yoktur.
abstract interface class UserFiles {
  /// Kaydedilirse true, kullanıcı vazgeçerse false.
  Future<bool> save(String name, String text);

  /// Dosyanın içi; kullanıcı vazgeçerse null.
  Future<String?> open();
}

class AndroidFiles implements UserFiles {
  static const _channel = MethodChannel('yako/files');

  @override
  Future<bool> save(String name, String text) async =>
      await _channel.invokeMethod<bool>('save', {'name': name, 'text': text}) ??
      false;

  @override
  Future<String?> open() => _channel.invokeMethod<String>('open');
}
