import 'package:flutter/services.dart';

class WakeStatus {
  const WakeStatus({
    this.enabled = false,
    this.mic = false,
    this.canOpen = false,
    this.assistant = false,
  });

  final bool enabled;

  /// Mikrofon izni var mı?
  final bool mic;

  /// "Diğer uygulamaların üzerinde göster" izni var mı?
  final bool canOpen;

  /// Yako telefonun varsayılan asistanı mı (yan tuşla açılır mı)?
  final bool assistant;
}

/// "Hey Yako" deyince uygulamanın açılması (bkz. WakeService.kt).
abstract interface class Wake {
  Future<WakeStatus> status();
  Future<WakeStatus> enable();
  Future<WakeStatus> disable();

  /// Uygulama ekrandayken mikrofonu "Hey Yako" beklemesine verir veya geri
  /// alır. Şu an "Hey Yako" bekleniyorsa true döner.
  Future<bool> rest(bool on);

  /// Uygulama ekrandayken "Hey Yako" duyulunca çağrılır.
  set onWoken(void Function()? callback);

  /// Uygulamanın kendini açabilmesi için gereken izin ekranını açar.
  Future<void> openPermission();

  /// Varsayılan asistanın seçildiği telefon ayarını açar.
  Future<void> openAssistant();
}

class AndroidWake implements Wake {
  static const _channel = MethodChannel('yako/wake');

  @override
  Future<WakeStatus> status() => _status('status');

  @override
  Future<WakeStatus> enable() => _status('enable');

  @override
  Future<WakeStatus> disable() => _status('disable');

  @override
  Future<bool> rest(bool on) async =>
      await _channel.invokeMethod<bool>('rest', on) ?? false;

  @override
  set onWoken(void Function()? callback) => _channel.setMethodCallHandler(
    callback == null
        ? null
        : (call) async {
            if (call.method == 'woken') callback();
          },
  );

  @override
  Future<void> openPermission() =>
      _channel.invokeMethod<void>('openPermission');

  @override
  Future<void> openAssistant() => _channel.invokeMethod<void>('openAssistant');

  Future<WakeStatus> _status(String method) async {
    final map = await _channel.invokeMapMethod<String, bool>(method) ?? {};
    return WakeStatus(
      enabled: map['enabled'] ?? false,
      mic: map['mic'] ?? false,
      canOpen: map['canOpen'] ?? false,
      assistant: map['assistant'] ?? false,
    );
  }
}
