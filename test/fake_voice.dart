import 'dart:async';

import 'package:yako/voice/voice.dart';

const silence = VoiceException('duymadım', kind: VoiceProblem.silence);
const hiccup = VoiceException('tökezledim', kind: VoiceProblem.hiccup);

/// Söz duyuldu ama sonuç gelmedi.
class Cut {
  const Cut(this.text);
  final String text;
}

/// Sıradaki sözleri/hataları verir; sıra bitince iptal edilene kadar bekler.
class FakeVoice implements Voice {
  final script = <Object>[];
  final spoken = <String>[];
  final said = <(String, String, double)>[];
  final ears = <String>[];
  final clips = <(String, int, int, double)>[];
  bool noClips = false;
  int listens = 0;
  Completer<String?>? open;
  Completer<void>? speaking;

  @override
  Future<String?> listen({
    required void Function(String) onPartial,
    String language = turkish,
  }) async {
    ears.add(language);
    if (open != null) throw StateError('iki dinleme çakıştı');
    listens++;
    if (script.isEmpty) return (open = Completer()).future;
    final next = script.removeAt(0);
    if (next is Cut) {
      onPartial(next.text);
      throw silence;
    }
    if (next is! String) throw next;
    onPartial(next);
    return next;
  }

  @override
  Future<void> cancelListening() async {
    open?.complete(null);
    open = null;
  }

  @override
  Future<void> speak(
    String text, {
    required void Function(double) onMouth,
    String language = turkish,
    double rate = 1,
  }) async {
    if (mute) throw const VoiceException('ses yok');
    spoken.add(text);
    said.add((text, language, rate));
    onMouth(0.7);
    await speaking?.future;
  }

  @override
  Future<void> play(String uri, int from, int to, {double rate = 1}) async {
    if (noClips) throw const VoiceException('çalamadım');
    clips.add((uri, from, to, rate));
  }

  /// Ses hizmeti bozuk mu?
  bool mute = false;

  int releases = 0;

  @override
  Future<void> release() async => releases++;

  @override
  Future<void> stopSpeaking() async {
    speaking?.complete();
    speaking = null;
  }
}
