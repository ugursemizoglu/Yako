import 'package:flutter/services.dart';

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
