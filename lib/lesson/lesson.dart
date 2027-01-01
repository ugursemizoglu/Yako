import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ai/chat_provider.dart';
import '../library/language.dart';
import '../library/library.dart';
import '../tasks/phone.dart';
import '../tasks/task_planner.dart';
import '../tasks/turkish.dart';
import '../voice/voice.dart';
import 'compare.dart';
import 'lesson_store.dart';
import 'teaser.dart';

/// Derste çalışılacak bir cümle.
class LessonLine {
  const LessonLine(
    this.text, {
    this.from = 0,
    this.to = 0,
    this.media,
    this.next,
    this.review,
  });

  final String text;
  final int from;
  final int to;

  /// Ses veya videonun adresi; yoksa telefonun sesi okur.
  final String? media;

  /// Bu cümle bitince dosyada kalınacak yer.
  final int? next;

  /// Tekrar zamanı gelen kelime için soruluyorsa.
  final StudyWord? review;
}

enum LessonMode { listen, shadow }

enum LessonPhase { ready, speaking, listening, paused, done }

enum LessonCommand { repeat, slower, skip, mute, finish, emergency }

/// Ders sırasında Türkçe söylenen komut; anlaşılmazsa null.
LessonCommand? parseLessonCommand(String text) {
  if (localCommand(text)?.name == 'ara') return LessonCommand.emergency;
  final folded = fold(text);
  final words = folded.split(' ');
  bool any(List<String> starts) =>
      words.any((w) => starts.any((s) => w.startsWith(s)));
  if (folded.contains('dalga gec') || any(['takilma'])) {
    return LessonCommand.mute;
  }
  if (any(['bitir', 'bitti', 'yeter', 'kapat', 'birak'])) {
    return LessonCommand.finish;
  }
  if (any(['yavas'])) return LessonCommand.slower;
  if (words.any(const {'gec', 'gecelim', 'gecebilirsin', 'atla'}.contains)) {
    return LessonCommand.skip;
  }
  if (any(['tekrar', 'daha', 'evet', 'devam'])) return LessonCommand.repeat;
  return null;
}

/// Dinleme ve gölgeleme dersi. Yapay zekaya hiçbir şey göndermez.
class Lesson extends ChangeNotifier {
  Lesson({
    required this.voice,
    required this.planner,
    required this.store,
    required this.library,
    required this.language,
    required this.title,
    required this.lines,
    required this.teaser,
    this.file,
    this.gap = const Duration(milliseconds: 600),
  });

  /// Cümleye bundan az benzeyen söz komut olabilir.
  static const unclear = 0.3;
  static const maxTries = 3;
  static const slow = 0.7;

  final Voice voice;
  final TaskPlanner planner;
  final LessonStore store;
  final Library library;
  final Language language;
  final String title;
  final List<LessonLine> lines;
  final Teaser teaser;

  /// Kalınan yerin yazılacağı dosya; yalnızca tekrarda null.
  final String? file;
  final Duration gap;

  LessonPhase phase = LessonPhase.ready;
  LessonMode mode = LessonMode.shadow;
  int index = 0;
  int practised = 0;

  /// Son denemenin sonucu ve duyulan söz.
  Comparison? result;
  String heard = '';

  /// Yako'nun Türkçe sözü.
  String said = '';
  String? notice;

  /// Son sözde takıldı mı? "Dalga geçme" düğmesi için.
  bool teased = false;

  /// Son sözde övdü mü?
  bool praised = false;

  int _session = 0;
  bool _active = false;
  bool _disposed = false;
  LessonCommand? _request;
  bool _noMedia = false;

  /// Son dinlemenin sonu yetişmedi mi?
  bool _cut = false;

  /// Bu derste kaç kez yanlış çıktı.
  final _misses = <String, int>{};

  /// Yanlış çıkmış, henüz düzelmemiş kelimeler.
  final _open = <String>{};

  LessonLine? get line => index < lines.length ? lines[index] : null;

  /// Bu derste iki kez yanlış çıkan kelimeler.
  List<String> get hard => [
    for (final e in _misses.entries)
      if (e.value > 1) e.key,
  ];

  bool _on(int session) => session == _session && !_disposed;

  Future<void> start(LessonMode mode) async {
    if (_active || line == null) return;
    _active = true;
    final session = ++_session;
    this.mode = mode;
    notice = null;
    _request = null;
    unawaited(_awake(true));
    try {
      if (mode == LessonMode.shadow && practised == 0) {
        await _say('Dinle, sonra aynısını söyle.', session);
        // Girişi kesmek cümleyi geçmek değildir.
        if (_request == LessonCommand.skip) _request = null;
      }
      while (_on(session) && line != null) {
        final go = mode == LessonMode.listen
            ? await _listenLine(line!, session)
            : await _shadowLine(line!, session);
        if (!_on(session) || !go) return;
        if ((file, line!.next) case (final file?, final next?)) {
          await store.leave(language, file, next);
        }
        practised++;
        if (!_on(session)) return;
        index++;
        result = null;
        heard = '';
      }
      if (_on(session)) await _close(session);
    } on VoiceException catch (e) {
      if (_on(session)) notice = e.message;
    } on TaskException catch (e) {
      if (_on(session)) notice = e.message;
    } finally {
      if (_on(session)) {
        _active = false;
        if (phase != LessonPhase.done) _set(LessonPhase.paused);
        unawaited(_awake(false));
        unawaited(voice.release());
      }
    }
  }

  Future<void> _close(int session) async {
    final text = practised == 0
        ? 'Dersi bitirdim.'
        : 'Ders bitti. $practised cümle çalıştık.'
              '${hard.isEmpty ? '' : ' ${hard.length} kelimeyi sonra yine sorarım.'}';
    _request = null;
    await _say(text, session);
    if (_on(session)) _set(LessonPhase.done);
  }

  /// Ara verir; [start] kaldığı cümleden sürer.
  Future<void> pause() async {
    if (!_active) return;
    _active = false;
    _session++;
    _set(LessonPhase.paused);
    await Future.wait([
      voice.cancelListening(),
      voice.stopSpeaking(),
      voice.release(),
      _awake(false),
    ]);
  }

  /// Ekrandaki düğmeler.
  Future<void> press(LessonCommand command) async {
    if (command == LessonCommand.mute) {
      teaser.muted = true;
      teased = false;
      if (!_disposed) notifyListeners();
      return;
    }
    if (command == LessonCommand.emergency) {
      await pause();
      return _emergency();
    }
    if (command == LessonCommand.finish && !_active) {
      _set(LessonPhase.done);
      return;
    }
    if (!_active) return;
    _request = command;
    await Future.wait([voice.cancelListening(), voice.stopSpeaking()]);
  }

  /// Kelimeyi tekrar listesine ekler veya çıkarır.
  Future<void> toggle(String word) async {
    final plain = plainWord(word);
    final current = line;
    if (plain.isEmpty || current == null) return;
    final known = (await store.words()).any(
      (w) => w.language == language && w.word == plain,
    );
    await (known
        ? store.forget(language, plain)
        : store.learn(language, plain, current.text, planner.now()));
  }

  // --- Bir cümle. false: ders burada durur ---

  Future<bool> _listenLine(LessonLine line, int session) async {
    var rate = 1.0;
    while (_on(session)) {
      await _play(line, rate, session);
      if (_request == null) await Future<void>.delayed(gap);
      if (!_on(session)) return false;
      switch (_take()) {
        case null || LessonCommand.skip:
          return true;
        case LessonCommand.finish:
          await _close(session);
          return false;
        case LessonCommand.slower:
          rate = slow;
        default:
          break;
      }
    }
    return false;
  }

  Future<bool> _shadowLine(LessonLine line, int session) async {
    var rate = 1.0;
    var tries = 0;
    var lost = 0;
    var silences = 0;
    while (_on(session)) {
      await _play(line, rate, session);
      var command = _request;
      if (command == null) {
        final text = await _hear(language.tag, session);
        if (!_on(session)) return false;
        command = _request;
        if (command == null && text == null) {
          if (++silences < 3) continue;
          notice = 'Seni duyamadım, ara verdim.';
          return false;
        }
        if (command == null) {
          silences = 0;
          heard = text!;
          final outcome = result = compare(
            line.text,
            text,
            language,
            cut: _cut,
          );
          if (_calls112(text) && !_calls112(line.text)) {
            command = LessonCommand.emergency;
          } else if (outcome.score < unclear) {
            if (++lost > 2) {
              await _say('Buna sonra döneriz, geçiyorum.', session);
              return true;
            }
            command = await _askTurkish(session) ?? LessonCommand.repeat;
            result = null;
            heard = '';
          } else {
            if (await _judge(line, outcome, tries == 0, session)) return true;
            if (!_on(session)) return false;
            if (_request == null && ++tries >= maxTries) return true;
            rate = slow;
            command = _request;
            if (command == null) continue;
          }
        }
      }
      _request = null;
      switch (command) {
        case LessonCommand.skip:
          return true;
        case LessonCommand.finish:
          await _close(session);
          return false;
        case LessonCommand.emergency:
          await _emergency();
          return false;
        case LessonCommand.mute:
          teaser.muted = true;
          await _say('Tamam, sustum.', session);
        case LessonCommand.slower:
          rate = slow;
        case LessonCommand.repeat:
          break;
      }
    }
    return false;
  }

  /// Sonucu söyler ve kelimeleri kaydeder. Cümle doğruysa true.
  Future<bool> _judge(
    LessonLine line,
    Comparison outcome,
    bool first,
    int session,
  ) async {
    final wrong = {
      for (final w in outcome.where((s) => s != WordState.right)) plainWord(w),
    };
    final right = {
      for (final w in outcome.where((s) => s == WordState.right)) plainWord(w),
    }..removeAll(wrong);
    final fixed = _open.intersection(right);
    _open
      ..removeAll(fixed)
      ..addAll(wrong);
    for (final word in wrong) {
      final count = _misses[word] = (_misses[word] ?? 0) + 1;
      // İlki ses tanımanın hatası olabilir.
      if (count == 2) {
        await store.learn(language, word, line.text, planner.now());
      }
    }
    if (line.review case final review? when first) {
      if (right.contains(review.word)) {
        await store.knew(review, planner.now());
      } else {
        await store.learn(language, review.word, line.text, planner.now());
      }
    }
    if (!_on(session)) return false;

    if (fixed.isNotEmpty) {
      await _say(teaser.praise(), session, praise: true);
    } else if (wrong.isEmpty) {
      await _say('Doğru.', session);
    }
    if (wrong.isEmpty) return true;
    final tease = teaser.onMistake(repeated: wrong.any((w) => _misses[w]! > 1));
    if (tease != null) await _say(tease, session, tease: true);
    final missing = outcome.where((s) => s == WordState.missing);
    final told = wrong.take(2).toList();
    final onlyMissing = missing.map(plainWord).toSet().containsAll(told);
    await _say(
      onlyMissing ? 'Eksik kalan:' : 'Yanlış çıkan:',
      session,
      tease: tease != null,
      shown: [
        ?tease,
        '${onlyMissing ? 'Eksik' : 'Yanlış'}: ${wrong.join(', ')}',
      ].join('\n'),
    );
    for (final word in told) {
      await _speak(word, language.tag, slow, session);
    }
    return false;
  }

  /// Cümleye benzemeyen söz Türkçe bir istek olabilir; yabancı dilde dinlerken
  /// telefon onu tanıyamaz.
  Future<LessonCommand?> _askTurkish(int session) async {
    await _say(
      'Bunu çıkaramadım. Tekrar mı, geçeyim mi, dersi bitireyim mi?',
      session,
    );
    if (_request != null) return _request;
    final answer = await _hear('tr-TR', session);
    return _request ?? (answer == null ? null : parseLessonCommand(answer));
  }

  static bool _calls112(String text) =>
      RegExp(r'(^|\D)1\s?1\s?2(\D|$)').hasMatch(text);

  Future<void> _emergency() async {
    final plan = await planner.plan(const ToolCall('ara', {'kisi': '112'}));
    if (plan.before case final text?) {
      said = text;
      if (!_disposed) notifyListeners();
      try {
        await voice.speak(text, onMouth: (_) {});
      } on VoiceException {
        // Ses bozuk diye 112 ekranı yarım kalmasın.
      }
    }
    await plan.run!();
  }

  // --- Ses ---

  LessonCommand? _take() {
    final request = _request;
    _request = null;
    return request;
  }

  Future<void> _play(LessonLine line, double rate, int session) async {
    if (!_on(session) || _request != null) return;
    _set(LessonPhase.speaking);
    if (line.media case final media? when !_noMedia) {
      try {
        // Altyazının zamanı sözün başını veya sonunu kesebiliyor.
        return await voice.play(
          media,
          line.from < 150 ? 0 : line.from - 150,
          line.to + 250,
          rate: rate,
        );
      } on VoiceException {
        if (!_on(session)) return;
        _noMedia = true;
        notice = 'Dosyanın sesini çalamadım, cümleleri ben okuyorum.';
      }
    }
    await _speak(line.text, language.tag, rate, session);
  }

  Future<void> _say(
    String text,
    int session, {
    bool tease = false,
    bool praise = false,
    String? shown,
  }) async {
    if (!_on(session) || _request != null) return;
    said = shown ?? text;
    teased = tease;
    praised = praise;
    await _speak(text, 'tr-TR', 1, session);
  }

  Future<void> _speak(String text, String tag, double rate, int session) async {
    if (!_on(session) || _request != null) return;
    _set(LessonPhase.speaking);
    await voice.speak(text, onMouth: (_) {}, language: tag, rate: rate);
  }

  /// Duyulan söz; sessizlikte veya kesilince null.
  Future<String?> _hear(String tag, int session) async {
    for (var hiccups = 0; ; hiccups++) {
      if (!_on(session) || _request != null) return null;
      _set(LessonPhase.listening);
      try {
        _cut = false;
        var partial = '';
        try {
          return await voice.listen(
            onPartial: (text) => partial = text,
            language: tag,
          );
        } on VoiceException catch (e) {
          // Google İngilizcede sözü duyup sonucu bazen atıyor; elde o ana
          // kadar duyulan kalıyor.
          if (e.kind != VoiceProblem.silence || partial.isEmpty) rethrow;
          _cut = true;
          return partial;
        }
      } on VoiceException catch (e) {
        if (e.kind == VoiceProblem.silence) return null;
        if (e.kind == VoiceProblem.blocked || hiccups >= 2) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
  }

  Future<void> _awake(bool on) async {
    try {
      await library.files.awake(on);
    } on TaskException {
      // Ekran kendi süresinde kapanır.
    }
  }

  void _set(LessonPhase next) {
    phase = next;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    pause();
    _disposed = true;
    super.dispose();
  }
}

/// Dersleri kurar. Aynı anda yalnızca bir ders sürer.
class Lessons {
  Lessons({
    required this.voice,
    required this.planner,
    required this.store,
    required this.library,
  });

  static const sentences = 10;
  static const reviews = 5;

  final Voice voice;
  final TaskPlanner planner;
  final LessonStore store;
  final Library library;

  Lesson? _current;

  /// Sohbet mikrofonu almadan önce.
  Future<void> stop() async => _current?.pause();

  /// [item] null ise yalnızca tekrar zamanı gelen kelimeler çalışılır.
  Future<Lesson> open(Language language, LibraryItem? item) async {
    final due = (await store.due(language, planner.now())).take(reviews);
    final lines = [
      for (final w in due) LessonLine(w.sentence, review: w),
      if (item?.text case final file?)
        ...await _fresh(language, file, item!.media),
    ];
    if (lines.isEmpty) {
      throw const TaskException('Burada çalışılacak cümle bulamadım.');
    }
    return _current = Lesson(
      voice: voice,
      planner: planner,
      store: store,
      library: library,
      language: language,
      title: item?.name ?? 'Kelime tekrarı',
      lines: lines,
      teaser: Teaser(await store.tease(), language),
      file: item?.text,
    );
  }

  Future<List<LessonLine>> _fresh(
    Language language,
    String file,
    String? media,
  ) async {
    final all = await library.sentences(language, file);
    final uri = media == null ? null : await library.mediaUri(language, media);
    List<LessonLine> from(int start) => [
      for (var i = start; i < all.length; i++)
        // Tek kelimelik ve çok uzun cümleler gölgelemeye uygun değil.
        if (all[i].text.split(' ').length case >= 2 && <= 18)
          LessonLine(
            all[i].text,
            from: all[i].from ?? 0,
            to: all[i].to ?? 0,
            media: all[i].from == null ? null : uri,
            next: i + 1,
          ),
    ].take(sentences).toList();

    final rest = from(await store.place(language, file));
    return rest.isEmpty ? from(0) : rest; // Dosya bittiyse başa döner.
  }
}
