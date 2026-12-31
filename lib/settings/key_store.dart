import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Gemini anahtarını Android Keystore ile şifreleyip cihazda saklar.
abstract interface class KeyStore {
  Future<String?> read();
  Future<void> write(String key);
  Future<void> delete();
}

class SecureKeyStore implements KeyStore {
  static const _name = 'gemini_api_key';
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() async {
    try {
      final key = await _storage.read(key: _name);
      return key == null || key.isEmpty ? null : key;
    } on PlatformException {
      // Şifre çözülemiyorsa anahtar yok sayılır; kullanıcı yeniden girer.
      return null;
    }
  }

  @override
  Future<void> write(String key) => _storage.write(key: _name, value: key);

  @override
  Future<void> delete() => _storage.delete(key: _name);
}
