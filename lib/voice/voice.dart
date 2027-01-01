import 'package:flutter/services.dart';

const turkish = 'tr-TR';

/// Yako'nun kulağı ve sesi.
abstract interface class Voice {
  /// Kullanıcıyı dinler. Dinleme iptal edilirse null döner.
  /// Sorun olursa [VoiceException] fırlatır.
  /// [language] "tr-TR" gibi.
  Future<String?> listen({
    required void Function(String text) onPartial,
    String language = turkish,
  });

  Future<void> cancelListening();

  /// Metni okur; okuma bitince veya durdurulunca tamamlanır.
  /// [onMouth] ses çalarken ağzın açıklığını (0-1) bildirir.
  Future<void> speak(
    String text, {
    required void Function(double level) onMouth,
    String language = turkish,
    double rate = 1,
  });

  /// Ses veya videonun [from] ile [to] milisaniyeleri arasını çalar;
  /// [stopSpeaking] susturur.
  Future<void> play(String uri, int from, int to, {double rate = 1});

  Future<void> stopSpeaking();

  /// Sohbet bitti: sohbet için duraklatılan müzik kaldığı yerden çalabilir.
  Future<void> release();
}

enum VoiceProblem {
  /// Kimse konuşmadı.
  silence,

  /// Ses hizmeti tökezledi; tekrar denemek işe yarayabilir.
  hiccup,

  /// Kullanıcının bir şey yapması gerekiyor.
  blocked,
}

class VoiceException implements Exception {
  const VoiceException(this.message, {this.kind = VoiceProblem.blocked});

  final String message;
  final VoiceProblem kind;

  @override
  String toString() => message;
}

/// Android'in SpeechRecognizer ve TextToSpeech hizmetleri (bkz. VoiceBridge.kt).
class AndroidVoice implements Voice {
  AndroidVoice() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'partial':
          _onPartial?.call(call.arguments as String);
        case 'mouth':
          _onMouth?.call(call.arguments as double);
      }
    });
  }

  static const _channel = MethodChannel('yako/voice');

  static const _messages = {
    'no_speech': 'Seni duyamadım. Bir daha söyler misin?',
    'mic_denied':
        'Seni duyabilmem için mikrofon izni gerekiyor. Telefonun ayarlarında '
        'Yako uygulamasına mikrofon izni verir misin?',
    'network': 'Seni anlamak için internete ulaşamadım.',
    'language':
        'Telefonunda Türkçe dinleme paketi yok. İndirmeyi başlattım, birkaç '
        'dakika sonra tekrar dener misin?',
    'unavailable': 'Bu telefonda konuşma tanıma hizmeti bulamadım.',
    'busy': 'Mikrofon şu an meşgul. Birazdan tekrar dener misin?',
    'no_voice':
        'Telefonunda Türkçe ses yok. Ayarlarda "Metin okuma" bölümünden '
        'Türkçe sesi indirebilirsin.',
    'no_clip': 'Dosyanın sesini çalamadım.',
  };

  /// Derste çalışılan dil için.
  static const _foreign = {
    'language':
        'Telefonunda bu dilin dinleme paketi yok. İndirmeyi başlattım, birkaç '
        'dakika sonra tekrar dener misin?',
    'no_voice':
        'Telefonunda bu dilin sesi yok. Ayarlarda "Metin okuma" bölümünden '
        'indirebilirsin.',
  };

  void Function(String)? _onPartial;
  void Function(double)? _onMouth;

  @override
  Future<String?> listen({
    required void Function(String) onPartial,
    String language = turkish,
  }) {
    _onPartial = onPartial;
    return _call<String>('listen', {'language': language});
  }

  @override
  Future<void> cancelListening() => _call<void>('cancelListening');

  @override
  Future<void> speak(
    String text, {
    required void Function(double) onMouth,
    String language = turkish,
    double rate = 1,
  }) {
    _onMouth = onMouth;
    return _call<void>('speak', {
      'text': text,
      'language': language,
      'rate': rate,
    });
  }

  @override
  Future<void> play(String uri, int from, int to, {double rate = 1}) {
    _onMouth = null;
    return _call<void>('play', {
      'uri': uri,
      'from': from,
      'to': to,
      'rate': rate,
    });
  }

  @override
  Future<void> stopSpeaking() => _call<void>('stopSpeaking');

  @override
  Future<void> release() => _call<void>('release');

  Future<T?> _call<T>(String method, [Map<String, Object>? argument]) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on PlatformException catch (e) {
      throw VoiceException(
        ((argument?['language'] ?? turkish) == turkish
                ? null
                : _foreign[e.code]) ??
            _messages[e.code] ??
            'Seste bir sorun oldu. Bir daha dener misin?',
        kind: switch (e.code) {
          'no_speech' => VoiceProblem.silence,
          'busy' || 'failed' => VoiceProblem.hiccup,
          _ => VoiceProblem.blocked,
        },
      );
    }
  }
}
