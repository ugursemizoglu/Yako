import 'dart:async';

import 'package:flutter/services.dart';

import 'chat_provider.dart';

enum ModelState {
  none,
  downloading,

  /// Wi-Fi bekliyor.
  waiting,
  verifying,
  ready,
  failed,
}

class ModelStatus {
  const ModelStatus(
    this.state, {
    this.done = 0,
    this.total = 0,
    this.use = true,
  });

  final ModelState state;
  final int done;
  final int total;

  /// Derste kullanılsın mı?
  final bool use;
}

/// Telefona inen model (bkz. ModelBridge.kt).
abstract interface class LocalModel {
  Future<ModelStatus> status();

  /// Yer veya bellek yetmezse [ChatException].
  Future<ModelStatus> download();

  /// İndirmeyi de iptal eder.
  Future<ModelStatus> delete();
  Future<ModelStatus> use(bool on);

  /// Modeli belleğe alır; ilk cevap beklemesin.
  Future<void> warm();
  Future<String> reply(String system, List<String> messages);
  Future<void> cancel();

  /// Bellekten çıkarır.
  Future<void> close();
}

class AndroidLocalModel implements LocalModel {
  static const _channel = MethodChannel('yako/model');

  Future<T?> _call<T>(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on PlatformException catch (e) {
      throw ChatException(switch (e.code) {
        'no_space' =>
          'Telefonda yeterli yer yok. Yaklaşık 3,5 GB boş yer gerekiyor.',
        'weak' => 'Bu telefonun belleği bu model için yetmiyor.',
        _ => 'Telefondaki model cevap veremedi.',
      });
    }
  }

  Future<ModelStatus> _status(String method, [Object? argument]) async {
    final map = await _call<Map<Object?, Object?>>(method, argument) ?? {};
    return ModelStatus(
      ModelState.values.asNameMap()[map['state']] ?? ModelState.none,
      done: map['done'] as int? ?? 0,
      total: map['total'] as int? ?? 0,
      use: map['use'] as bool? ?? true,
    );
  }

  @override
  Future<ModelStatus> status() => _status('status');
  @override
  Future<ModelStatus> download() => _status('download');
  @override
  Future<ModelStatus> delete() => _status('delete');
  @override
  Future<ModelStatus> use(bool on) => _status('use', on);
  @override
  Future<void> warm() => _call<void>('warm');
  @override
  Future<String> reply(String system, List<String> messages) async =>
      await _call<String>('reply', {'system': system, 'messages': messages}) ??
      '';
  @override
  Future<void> cancel() => _call<void>('cancel');
  @override
  Future<void> close() => _call<void>('close');
}

/// Ders sohbeti için telefondaki model. Yavaş kalırsa veya hata verirse o
/// dersin kalanında [backup] (Gemini) cevap verir.
class LocalProvider implements ChatProvider {
  LocalProvider(
    this._model,
    this._backup, {
    this.firstLimit = const Duration(seconds: 30),
    this.limit = const Duration(seconds: 12),
  }) {
    // Hata verirse ilk soruda yedeğe geçilir.
    unawaited(_model.warm().catchError((Object _) {}));
  }

  final LocalModel _model;

  /// Gemini anahtarı yoksa null.
  final ChatProvider? _backup;

  /// İlk cevapta model belleğe de alınır.
  final Duration firstLimit;
  final Duration limit;

  bool _first = true;
  bool _gaveUp = false;

  @override
  Future<ChatReply> reply({
    required String system,
    required List<ChatMessage> messages,
    List<ToolSpec> tools = const [],
  }) async {
    if (!_gaveUp) {
      try {
        final text = await _model
            .reply(system, [
              for (final m in messages)
                switch (m) {
                  UserSaid(:final text) || YakoSaid(:final text) => text,
                  TasksDone() => throw const ChatException(
                    'Telefondaki model telefon işi yapamaz.',
                  ),
                },
            ])
            .timeout(_first ? firstLimit : limit);
        _first = false;
        if (text.trim().isNotEmpty) return ChatReply(text);
      } on TimeoutException {
        await _giveUp();
        if (_backup == null) {
          throw const ChatException('Telefondaki model çok yavaş kaldı.');
        }
      } on ChatException {
        await _giveUp();
        if (_backup == null) rethrow;
      }
    }
    final backup = _backup;
    if (backup == null) {
      _gaveUp = false; // Kullanıcı "Devam et" derse yeniden denensin.
      throw const ChatException('Telefondaki model cevap veremedi.');
    }
    _gaveUp = true;
    return backup.reply(system: system, messages: messages, tools: tools);
  }

  Future<void> _giveUp() async {
    _gaveUp = _backup != null;
    try {
      await _model.cancel();
      if (_gaveUp) await _model.close();
    } on ChatException {
      // Zaten kapanmış olabilir.
    }
  }
}
