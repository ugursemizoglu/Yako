import 'package:flutter/services.dart';

class WakeStatus {
  const WakeStatus({
    this.enabled = false,
    this.mic = false,
    this.canOpen = false,
  });

  final bool enabled;

  /// Mikrofon izni var mı?
  final bool mic;

  /// "Diğer uygulamaların üzerinde göster" izni var mı?
  final bool canOpen;
}

/// "Hey Yako" deyince uygulamanın açılması (bkz. WakeService.kt).
abstract interface class Wake {
  Future<WakeStatus> status();
  Future<WakeStatus> enable();
  Future<WakeStatus> disable();

  /// Uygulamanın kendini açabilmesi için gereken izin ekranını açar.
  Future<void> openPermission();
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
  Future<void> openPermission() =>
      _channel.invokeMethod<void>('openPermission');

  Future<WakeStatus> _status(String method) async {
    final map = await _channel.invokeMapMethod<String, bool>(method) ?? {};
    return WakeStatus(
      enabled: map['enabled'] ?? false,
      mic: map['mic'] ?? false,
      canOpen: map['canOpen'] ?? false,
    );
  }
}
