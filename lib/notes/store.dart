import 'dart:convert';

import 'package:flutter/services.dart';

import '../tasks/phone.dart';

/// Cihazda saklanan küçük metin dosyaları (bkz. StoreBridge.kt).
abstract interface class Store {
  /// Hiç yazılmadıysa null.
  Future<String?> read(String name);
  Future<void> write(String name, String text);
}

class AndroidStore implements Store {
  static const _channel = MethodChannel('yako/store');

  @override
  Future<String?> read(String name) =>
      _channel.invokeMethod<String>('read', {'name': name});

  @override
  Future<void> write(String name, String text) =>
      _channel.invokeMethod<void>('write', {'name': name, 'text': text});
}

/// Bir listeyi JSON olarak saklar. Dosya okunamıyorsa hata verir; boş sayılsaydı
/// ilk yeni kayıt eskilerin üzerine yazılırdı.
class JsonFile {
  const JsonFile(this._store, this._name, this._label);

  final Store _store;
  final String _name;

  /// Hata cümlesinin başı: "Not", "Liste".
  final String _label;

  Future<List<T>> read<T>(T Function(Map<String, dynamic> item) parse) async {
    try {
      final text = await _store.read(_name);
      if (text == null) return [];
      return [
        for (final item in jsonDecode(text) as List<dynamic>)
          parse(item as Map<String, dynamic>),
      ];
    } on PlatformException {
      throw TaskException('$_label dosyama ulaşamadım.');
    } on FormatException {
      throw TaskException('$_label dosyam bozulmuş, okuyamıyorum.');
    } on TypeError {
      throw TaskException('$_label dosyam bozulmuş, okuyamıyorum.');
    }
  }

  Future<void> write(List<Map<String, Object?>> items) async {
    try {
      await _store.write(_name, jsonEncode(items));
    } on PlatformException {
      throw const TaskException('Bunu kaydedemedim. Telefonda yer var mı?');
    }
  }
}
