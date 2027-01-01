import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../ai/chat_provider.dart';
import '../library/language.dart';
import '../library/library.dart';
import '../tasks/phone.dart';
import '../tasks/task_planner.dart';
import '../tasks/turkish.dart';
import '../voice/voice.dart';
import 'chat.dart';
import 'compare.dart';
import 'lesson_store.dart';
import 'method.dart';
import 'producer.dart';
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
    this.meaning,
    this.made,
    this.step = Step.shadow,
    this.extra = false,
    this.parts = const [],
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

  /// Üretilmiş cümlenin Türkçesi.
  final String? meaning;

  /// Bitince çalışılmış sayılacak üretilmiş cümle.
  final String? made;

  final Step step;

  /// Aynı cümlenin başka bir adımı; cümle sayısına katılmaz.
  final bool extra;

  /// Dinleyip anlatırken çalınacak cümleler.
  final List<LessonLine> parts;
}

/// Cümleleri yöntemin adımlarına dizer.
List<LessonLine> arrange(
  List<LessonLine> sentences,
  List<Step> steps,
  Map<String, String> chunks,
) {
  final main = steps.contains(Step.shadow) ? Step.shadow : Step.listen;
  // Anlatmak ve kalıp, cümleyle en az bir kez karşılaşmayı gerektirir.
  final order = [if (!steps.contains(main)) main, ...steps];
  return [
    for (final step in order)
      ...switch (step) {
        Step.listen || Step.shadow => [
          for (final s in sentences)
            LessonLine(
              s.text,
              from: s.from,
              to: s.to,
              media: s.media,
              next: step == main ? s.next : null,
              made: step == main ? s.made : null,
              meaning: s.meaning,
              step: step,
              extra: step != main,
            ),
        ],
        Step.chunk => [
          for (final c in {for (final s in sentences) ?chunks[s.text]})
            LessonLine(c, step: step, extra: true),
        ],
        Step.retell => [
          for (var i = 0; i < sentences.length; i += 3)
            LessonLine(
              [for (final s in sentences.skip(i).take(3)) s.text].join(' '),
              parts: sentences.skip(i).take(3).toList(),
              step: step,
              extra: true,
            ),
        ],
      },
  ];
}

enum LessonMode { listen, shadow }

enum LessonPhase { ready, speaking, listening, thinking, paused, done }

enum LessonCommand {
  repeat,
  slower,
  skip,
  mute,

  /// Sohbette son sözü Türkçe açıkla.
  turkish,
  finish,
  emergency,
}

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

/// Dinleme ve gölgeleme dersi, sonunda istenirse [chat]. Sohbet dışında yapay
/// zekaya hiçbir şey göndermez.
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
    this.chat,
    this.limits = const {},
    this.gap = const Duration(milliseconds: 600),
  });

  /// Cümleye bundan az benzeyen söz komut olabilir.
  static const unclear = 0.3;
  static const maxTries = 3;
  static const slow = 0.7;
  static const chatTime = Duration(minutes: 3);

  /// Yabancı dilde cevap düşünmek zaman alır: sohbette soru üçüncü sessizlikte
  /// yavaşça yinelenir, bu kadarında ara verilir.
  static const chatSilences = 6;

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

  /// Cümlelerden sonraki sohbet.
  final LessonChat? chat;

  /// Adımın süresi dolunca kalan cümleleri atlanır.
  final Map<Step, Duration> limits;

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
  Step? _announced;

  /// Adımlarda geçen süre; ara verilen süre sayılmaz.
  final _spent = <Step, Duration>{};

  /// Sohbetteki son söz; ara verilince buradan sürer.
  ChatTurn? turn;
  Duration _chatted = Duration.zero;
  bool _chatIntro = false;
  bool _chatOver = false;

  /// Sohbetin özeti.
  List<SummaryLine> summary = const [];

  /// Cümleler bitti, sohbet sürüyor mu?
  bool get chatting => line == null && chat != null && !_chatOver;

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
    if (_active || (line == null && chat == null)) return;
    _active = true;
    final session = ++_session;
    this.mode = mode;
    notice = null;
    _request = null;
    unawaited(_awake(true));
    try {
      if (practised == 0) _announced = null;
      while (_on(session) && line != null) {
        final now = line!;
        if (limits[now.step] case final limit?
            when (_spent[now.step] ?? Duration.zero) >= limit) {
          index++;
          continue;
        }
        if (mode == LessonMode.listen && now.extra) {
          index++;
          continue;
        }
        if (mode == LessonMode.shadow && _announced != now.step) {
          _announced = now.step;
          await _say(switch (now.step) {
            Step.listen => 'Önce yalnızca dinle.',
            Step.chunk => 'Şimdi kalıpları tekrar et.',
            Step.shadow => 'Dinle, sonra aynısını söyle.',
            Step.retell => 'Şimdi dinle, sonra kendi cümlelerinle anlat.',
          }, session);
          // Girişi kesmek cümleyi geçmek değildir.
          if (_request == LessonCommand.skip) _request = null;
        }
        final since = planner.now();
        final go = mode == LessonMode.listen || now.step == Step.listen
            ? await _listenLine(now, session)
            : now.step == Step.retell
            ? await _retellLine(now, session)
            : await _shadowLine(now, session);
        _spent[now.step] =
            (_spent[now.step] ?? Duration.zero) +
            planner.now().difference(since);
        if (!_on(session) || !go) return;
        if ((file, now.next) case (final file?, final next?)) {
          await store.leave(language, file, next);
        }
        if (now.made case final made?) await store.useMade(language, made);
        if (!now.extra) practised++;
        if (!_on(session)) return;
        index++;
        result = null;
        heard = '';
      }
      if (_on(session) && chatting && mode == LessonMode.shadow) {
        if (!await _talk(session)) return;
        _chatOver = true;
      }
      if (_on(session)) await _close(session);
    } on ChatException catch (e) {
      if (!_on(session)) return;
      notice = e.message;
      // Ekrana bakılmıyor olabilir.
      _request = null;
      try {
        await _say(e.message, session);
      } on VoiceException {
        // Yazısı ekranda duruyor.
      }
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
    _request = null;
    _chatOver = true;
    final failed = await _summarize(session);
    if (!_on(session)) return;
    _request = null;
    await _say(
      [
        practised == 0
            ? 'Dersi bitirdim.'
            : 'Ders bitti. $practised cümle çalıştık.',
        if (hard.isNotEmpty) '${hard.length} kelimeyi sonra yine sorarım.',
        if (summary.isNotEmpty) 'Anlattıklarını senin için yazdım.',
        if (failed) 'Sohbetin özetini yazamadım.',
      ].join(' '),
      session,
    );
    for (final (text, _) in summary) {
      await _speak(text, language.tag, 1, session);
    }
    if (_on(session)) _set(LessonPhase.done);
  }

  /// Sohbetin özetini yazdırır ve saklar. Yazılamadıysa true döner.
  Future<bool> _summarize(int session) async {
    final chat = this.chat;
    if (chat == null || !chat.spoke || summary.isNotEmpty) return false;
    _set(LessonPhase.thinking);
    try {
      final lines = await chat.summary();
      if (lines.isEmpty) return true;
      await store.addSummaries([LessonSummary(planner.now(), language, lines)]);
      summary = lines;
      return false;
    } on ChatException {
      return true;
    } on TaskException {
      return true;
    }
  }

  // --- Sohbet. false: ders burada durur ---

  Future<bool> _talk(int session) async {
    final chat = this.chat!;
    if (!_chatIntro) {
      _chatIntro = true;
      await _say(
        'Şimdi biraz ${language.title} sohbet edelim. Takılırsan "Türkçe '
        'söyle" düğmesine bas.',
        session,
      );
      // Girişi kesmek sohbeti bitirmek değildir.
      if (_request == LessonCommand.skip) _request = null;
    }
    // Yeniden başlatıldıysa sohbet yeni bir soruyla sürsün.
    if (turn?.kind == TurnKind.help) turn = null;
    var rate = 1.0;
    var silences = 0;
    var since = planner.now();
    void count() {
      final now = planner.now();
      _chatted += now.difference(since);
      since = now;
    }

    while (_on(session)) {
      if (_request == null && turn == null) {
        turn = await _think(chat.open(), session);
        if (!_on(session)) return false;
      }
      final now = turn;
      if (now != null && silences % 3 == 0) {
        // Yardım sözü bir düğme yüzünden söylenmeden geçmesin.
        if (now.kind == TurnKind.help) _request = null;
        if (now.isTurkish) {
          await _say(now.text, session);
        } else {
          await _speak(now.text, language.tag, rate, session);
        }
        if (!_on(session)) return false;
        if (now.kind == TurnKind.help) return false;
        if (now.kind == TurnKind.end) return true;
      }
      rate = 1.0;
      final text = _request == null ? await _hear(language.tag, session) : null;
      if (!_on(session)) return false;
      var command = _take();
      if (command == null && text == null) {
        count();
        if (++silences < chatSilences) {
          if (silences == 3) rate = slow;
          continue;
        }
        notice = 'Seni duyamadım, ara verdim.';
        return false;
      }
      silences = 0;
      if (command == null) {
        heard = text!;
        if (_calls112(text)) {
          command = LessonCommand.emergency;
        } else if (soundsDangerous(text, language)) {
          // Modele bırakılmaz; küçük model kaçırabilir.
          turn = const ChatTurn(TurnKind.help, helpWords);
          continue;
        } else if (asksEnd(text, language)) {
          command = LessonCommand.finish;
        } else if (asksTurkish(text, language)) {
          command = LessonCommand.turkish;
        } else {
          count();
          final next = await _think(
            chat.answer(text, last: _chatted >= chatTime),
            session,
          );
          if (!_on(session)) return false;
          turn = _chatted >= chatTime && next.kind == TurnKind.talk
              ? ChatTurn(TurnKind.end, next.text)
              : next;
          continue;
        }
      }
      switch (command) {
        case LessonCommand.finish || LessonCommand.skip:
          return true;
        case LessonCommand.emergency:
          await _emergency();
          return false;
        case LessonCommand.turkish when now != null:
          turn = await _think(chat.inTurkish(), session);
          if (!_on(session)) return false;
        case LessonCommand.slower:
          rate = slow;
        default:
          break;
      }
    }
    return false;
  }

  /// Düşünürken gelen düğme beklemede kalır; cevap yine de kaybolmaz.
  Future<ChatTurn> _think(Future<ChatTurn> reply, int session) {
    if (_on(session)) _set(LessonPhase.thinking);
    return reply;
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
      if (chat?.spoke ?? false) {
        // Anlattıkları özetlenmeden gitmesin.
        index = lines.length;
        _chatOver = true;
        return start(LessonMode.shadow);
      }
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
        case LessonCommand.repeat || LessonCommand.turkish:
          break;
      }
    }
    return false;
  }

  /// Birkaç cümle dinletir, kullanıcı kendi sözleriyle anlatır. Doğru yanlış
  /// demez; hangi kelimeleri kullandığını söyler.
  Future<bool> _retellLine(LessonLine line, int session) async {
    final wanted = contentWords([for (final p in line.parts) p.text], language);
    var rate = 1.0;
    var silences = 0;
    var lost = 0;
    while (_on(session)) {
      for (final part in line.parts) {
        await _play(part, rate, session);
      }
      // Anlatırken durup düşünülür; susana kadar birkaç kez dinlenir.
      final told = <String>[];
      while (_on(session) && _request == null && told.length < 4) {
        final text = await _hear(language.tag, session);
        if (text == null) break;
        told.add(text);
        heard = told.join(' ');
        if (_calls112(text)) _request = LessonCommand.emergency;
      }
      if (!_on(session)) return false;
      var command = _take();
      if (command == null && told.isEmpty) {
        if (++silences < 2) continue;
        notice = 'Seni duyamadım, ara verdim.';
        return false;
      }
      if (command == null) {
        final said = told
            .join(' ')
            .split(RegExp(r'\s+'))
            .map(plainWord)
            .toSet();
        final used = wanted.where(said.contains).toList();
        if (used.isNotEmpty) {
          final left = wanted.where((w) => !said.contains(w)).take(4);
          await _say(
            used.length * 2 >= wanted.length
                ? 'Güzel anlattın.'
                : 'Tamam, anlattın. Birkaç kelime daha katabilirsin.',
            session,
            praise: used.length * 2 >= wanted.length,
            shown: [
              'Kullandıkların: ${used.join(', ')}',
              if (left.isNotEmpty)
                'Şunları da katabilirsin: ${left.join(', ')}',
            ].join('\n'),
          );
          command = _take();
          if (command == null) return _on(session);
        } else if (++lost > 2) {
          await _say('Buna sonra döneriz, geçiyorum.', session);
          return true;
        } else {
          command = await _askTurkish(session) ?? LessonCommand.repeat;
          heard = '';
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
        case LessonCommand.repeat || LessonCommand.turkish:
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
    this.producer,
    this.openChat,
    this.closeChat,
    this.gap = const Duration(milliseconds: 600),
  });

  static const sentences = 10;

  /// Günün dersi 10 dakikadır: 3 dinleme, 4 gölgeleme, 3 sohbet.
  static const daily = {
    Step.listen: Duration(minutes: 3),
    Step.shadow: Duration(minutes: 4),
  };

  /// Üç dakikalık dinlemeye yetecek kadar.
  static const dailySentences = 24;

  /// Yöntem birkaç adımlıysa ders uzamasın.
  static const fewer = 6;
  static const reviews = 5;

  final Voice voice;
  final TaskPlanner planner;
  final LessonStore store;
  final Library library;
  final Producer? producer;
  final Duration gap;

  /// Sohbetin yapay zekası; anahtar girilmediyse null döner.
  final Future<ChatProvider?> Function()? openChat;

  /// Kütüphane kapanınca telefondaki model bellekten çıksın.
  final Future<void> Function()? closeChat;

  Lesson? _current;

  /// Sohbet mikrofonu almadan önce.
  Future<void> stop() async => _current?.pause();

  /// [item] null ise yalnızca tekrar zamanı gelen kelimeler çalışılır.
  Future<Lesson> open(Language language, LibraryItem? item) async {
    final steps = await store.steps(language) ?? const [Step.shadow];
    final lines = [
      ...await _reviews(language),
      if (item?.text case final file?)
        ...await _arranged(
          language,
          await _fresh(language, file, item!.media, _most(steps)),
          steps,
        ),
    ];
    if (lines.isEmpty) {
      throw const TaskException('Burada çalışılacak cümle bulamadım.');
    }
    return _start(language, item?.name ?? 'Kelime tekrarı', lines, item?.text);
  }

  /// Günün dersi: dinleme, gölgeleme, sohbet. [item] yoksa yalnızca sohbet.
  /// Anahtar yoksa sohbetsiz olur.
  Future<Lesson> openDaily(Language language, LibraryItem? item) async {
    final file = item?.text;
    final provider = await openChat?.call();
    if (provider == null && file == null) {
      throw const TaskException(
        'Sohbet için Gemini anahtarı gerekiyor. Ayarlardan girebilirsin.',
      );
    }
    final sentences = file == null
        ? const <LessonLine>[]
        : await _fresh(language, file, item!.media, dailySentences);
    final reviews = file == null
        ? const <LessonLine>[]
        : await _reviews(language);
    final lines = [
      for (final l in arrange(sentences, const [Step.listen], const {}))
        LessonLine(
          l.text,
          from: l.from,
          to: l.to,
          media: l.media,
          step: Step.listen,
          extra: true,
        ),
      ...reviews,
      ...sentences,
    ];
    return _start(
      language,
      file == null ? '${language.title} sohbet' : 'Günün dersi',
      lines,
      file,
      limits: daily,
      chat: provider == null
          ? null
          : LessonChat(
              provider: provider,
              language: language,
              level: await store.level(language),
              phrases: await _today(language, sentences),
            ),
    );
  }

  /// Sohbette kullandırılacak kalıplar: önce bugünün cümlelerindekiler, sonra
  /// diğer dosyalardan.
  Future<List<String>> _today(
    Language language,
    List<LessonLine> sentences,
  ) async {
    final found = [for (final p in await library.phrases(language)) p.chunks];
    final said = [for (final s in sentences) ' ${sentenceKey(s.text)} '];
    return {
      for (final c in found.expand((c) => c))
        if (said.any((s) => s.contains(' ${sentenceKey(c)} '))) c,
      ...pickMixed(found, LessonChat.mostPhrases, random: Random()),
    }.take(LessonChat.mostPhrases).toList();
  }

  static int _most(List<Step> steps) =>
      steps.length > 1 ||
          steps.contains(Step.chunk) ||
          steps.contains(Step.retell)
      ? fewer
      : sentences;

  Future<List<LessonLine>> _reviews(Language language) async => [
    for (final w in (await store.due(language, planner.now())).take(reviews))
      LessonLine(w.sentence, review: w),
  ];

  Future<Lesson> _start(
    Language language,
    String title,
    List<LessonLine> lines,
    String? file, {
    LessonChat? chat,
    Map<Step, Duration> limits = const {},
  }) async {
    return _current = Lesson(
      chat: chat,
      limits: limits,
      gap: gap,
      voice: voice,
      planner: planner,
      store: store,
      library: library,
      language: language,
      title: title,
      lines: lines,
      teaser: Teaser(await store.tease(), language),
      file: file,
    );
  }

  /// Dosyadaki cümlelerin içinde geçen kalıplarla.
  Future<List<LessonLine>> _arranged(
    Language language,
    List<LessonLine> lines,
    List<Step> steps,
  ) async {
    final chunks = <String, String>{};
    if (steps.contains(Step.chunk)) {
      final all = [
        for (final p in await library.phrases(language)) ...p.chunks,
      ];
      for (final l in lines) {
        final key = ' ${sentenceKey(l.text)} ';
        final found = all
            .where((c) => key.contains(' ${sentenceKey(c)} '))
            .firstOrNull;
        if (found != null) chunks[l.text] = found;
      }
    }
    return arrange(lines, steps, chunks);
  }

  /// Kalıplardan üretilmiş yeni cümlelerle ders. Hazır cümle azaldıysa önce
  /// tek istekle yenilerini ürettirir.
  Future<Lesson> openMade(Language language) async {
    final steps =
        await store.steps(language) ?? const [Step.chunk, Step.shadow];
    final most = _most(steps);
    List<MadeSentence> ready(List<MadeSentence> all) =>
        all.where((m) => !m.used).toList();
    var stock = ready(await store.made(language));
    if (stock.length < most) {
      try {
        await produce(language);
      } on TaskException {
        // İnternet yoksa eldekiler çalışılır.
        if (stock.isEmpty) rethrow;
      }
      stock = ready(await store.made(language));
    }
    final now = stock.take(most).toList();
    return _start(language, 'Yeni cümleler', [
      ...await _reviews(language),
      ...arrange(
        [
          for (final m in now)
            LessonLine(m.text, meaning: m.meaning, made: m.text),
        ],
        steps,
        {for (final m in now) m.text: m.chunk},
      ),
    ], null);
  }

  /// Seçilen kalıplar ve kelimelerle yaklaşık 30 cümle ürettirir, saklar.
  Future<int> produce(Language language) async {
    final found = await library.phrases(language);
    final old = await store.made(language);
    final used = <String, int>{};
    for (final m in old) {
      final key = sentenceKey(m.chunk);
      used[key] = (used[key] ?? 0) + 1;
    }
    final chunks = pickMixed(
      [for (final p in found) p.chunks],
      Producer.mostChunks,
      used: used,
      random: Random(),
    );
    if (chunks.isEmpty) {
      throw const TaskException(
        'Dosyalarında kalıp bulamadım. Bir altyazı, yazı ya da yazısı '
        'seçilebilen bir pdf ekler misin?',
      );
    }
    final hard = [
      for (final w in await store.words())
        if (w.language == language) w.word,
    ];
    final usedWords = <String, int>{};
    for (final m in old) {
      for (final w in sentenceKey(m.text).split(' ')) {
        usedWords[w] = (usedWords[w] ?? 0) + 1;
      }
    }
    final fresh = await producer!.make(
      language: language,
      level: await store.level(language),
      chunks: chunks,
      words: pickMixed(
        [hard, for (final p in found) p.words],
        Producer.mostWords,
        used: usedWords,
        random: Random(),
      ),
      known: {for (final m in old) sentenceKey(m.text)},
    );
    await store.addMade(fresh);
    return fresh.length;
  }

  Future<List<LessonLine>> _fresh(
    Language language,
    String file,
    String? media,
    int most,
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
    ].take(most).toList();

    final rest = from(await store.place(language, file));
    return rest.isEmpty ? from(0) : rest; // Dosya bittiyse başa döner.
  }
}
