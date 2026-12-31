import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ai/chat_provider.dart';
import '../ai/persona.dart';
import '../tasks/phone.dart';
import '../tasks/task_planner.dart';
import '../tasks/turkish.dart';
import '../voice/voice.dart';

enum TalkPhase { idle, listening, thinking, confirming, speaking }

/// Yako'nun son cevabındaki duygu.
enum Feeling { calm, joy, trouble }

/// Düğmesiz sohbet: [start] ile başlar, [stop] diyene veya bir sorun çıkana
/// kadar dinle, sor, sesli cevap ver, yeniden dinle diye sürer.
class TalkController extends ChangeNotifier {
  TalkController({
    required this.voice,
    required this.openProvider,
    required this.planner,
    this.retryDelay = const Duration(milliseconds: 400),
    this.silenceLimit = const Duration(seconds: 30),
  }) {
    planner.phone.onReminder = _onReminder;
  }

  /// Yapay zekaya gönderilen en fazla eski adım sayısı.
  static const historyLimit = 20;

  /// Ses hizmeti üst üste bu kadar tökezlerse sohbet durur.
  static const maxHiccups = 3;

  /// Onay beklerken bu kadar sessizlik veya anlaşılmayan söz vazgeçmek sayılır.
  static const maxConsentTries = 3;

  final Voice voice;

  /// Anahtar yoksa null döner.
  final Future<ChatProvider?> Function() openProvider;
  final TaskPlanner planner;
  final Duration retryDelay;

  /// Bu kadar sessizlikten sonra sürekli dinleme bırakılır.
  final Duration silenceLimit;

  final List<ChatMessage> _history = [];

  /// Süren sohbetin kimliği; değişince eski sohbetin işleri yok sayılır.
  int _session = 0;
  bool _active = false;
  bool _disposed = false;

  /// Android'in kendi ekranı (kilit, saat) kısa süre öne geçtiğinde sohbet
  /// kesilmesin; ekran geri gelmezse [stop] sonradan uygulanır.
  bool _holding = false;
  bool _stopLater = false;

  Completer<bool>? _decision;

  /// Onay sorusuna cevap yerine söylenen komut (bkz. [localCommand]).
  String? _interrupt;

  /// Zamanı gelmiş, sohbette söylenmeyi bekleyen hatırlatmalar.
  final List<Reminder> _due = [];

  /// Kullanıcı şu an bir şey söylüyor mu?
  bool _hearing = false;

  TalkPhase phase = TalkPhase.idle;
  String heard = '';
  String said = '';
  String? notice;
  Feeling feeling = Feeling.calm;

  /// Uzun sessizlikten sonra veya "dinlen" denince uyuyor; "Hey Yako" veya düğme uyandırır.
  bool resting = false;

  /// Yako'nun sesi şu an çalıyor mu?
  bool talking = false;

  /// Onay beklenen iş; yoksa null.
  TaskPlan? pending;

  /// Konuşurken sesin açıklığı (0-1); bilinmiyorsa null.
  final mouth = ValueNotifier<double?>(null);

  Future<void> press() async {
    switch (phase) {
      case TalkPhase.idle:
        await start();
      case TalkPhase.listening:
        await stop();
      case TalkPhase.thinking:
        break; // Yanlışlıkla basınca cevap kaybolmasın.
      case TalkPhase.confirming:
        await decide(false);
      case TalkPhase.speaking:
        await voice.stopSpeaking(); // Susar ve dinlemeye geçer.
    }
  }

  /// Onay düğmeleri.
  Future<void> decide(bool yes) async {
    final decision = _decision;
    if (decision == null || decision.isCompleted) return;
    decision.complete(yes);
    await Future.wait([voice.cancelListening(), voice.stopSpeaking()]);
  }

  Future<void> start() async {
    _stopLater = false;
    if (_active) return;
    _active = true;
    resting = false;
    final session = ++_session;
    notice = null;
    _interrupt = null;
    _due.clear();
    _set(TalkPhase.listening);
    try {
      final provider = await openProvider();
      if (session != _session) return;
      if (provider == null) {
        return await _fail(
          'Konuşabilmemiz için önce ayarlardan Gemini anahtarını gir.',
          session,
        );
      }
      while (session == _session) {
        if (_interrupt == null && _due.isNotEmpty) {
          await _remind(_due.removeAt(0), session);
          continue;
        }
        final text = _interrupt ?? await _listen(session);
        _interrupt = null;
        if (text == null) {
          if (session != _session || _due.isEmpty) return;
          resting = false;
          continue;
        }
        await _answer(provider, text, session);
        if (resting) return;
      }
    } on ChatException catch (e) {
      await _fail(e.message, session);
    } on VoiceException catch (e) {
      await _fail(e.message, session);
    } catch (_) {
      // Hiçbir sorun sessiz kalmasın.
      await _fail('Beklenmedik bir sorun oldu. Bir daha dener misin?', session);
    } finally {
      if (session == _session) {
        _active = false;
        _set(TalkPhase.idle);
        unawaited(voice.release());
      }
    }
  }

  /// Sohbet sürüyorsa hatırlatmayı sıraya alır, dinliyorsa hemen söyletir.
  bool _onReminder(Reminder reminder) {
    if (!_active || resting) return false;
    if (_due.every((r) => r.id != reminder.id)) _due.add(reminder);
    // Kullanıcının sözü yarıda kesilmesin.
    if (phase == TalkPhase.listening && !_hearing) {
      unawaited(voice.cancelListening());
    }
    return true;
  }

  Future<void> _remind(Reminder reminder, int session) async {
    const again = 'Tamam mı, erteleyeyim mi?';
    heard = '';
    feeling = Feeling.calm;
    final answer = await _ask(
      const TaskPlan(
        choice: TaskChoice(
          question: again,
          no: '10 dk ertele',
          yes: 'Tamam',
          parse: parseReminder,
          then: _nothing,
        ),
        result: '',
      ),
      'Hatırlatma: ${reminder.text}. $again',
      again,
      parseReminder,
      session,
    );
    // Cevap yoksa telefon 2 dakika sonra yeniden hatırlatır.
    if (answer == null || session != _session) return;
    try {
      final phone = planner.phone;
      await (answer ? phone.forget(reminder.id) : phone.snooze(reminder.id));
      await _say(
        answer ? 'Tamam, kapattım.' : 'Tamam, 10 dakika sonra yine söylerim.',
        session,
      );
    } on TaskException catch (e) {
      await _say(e.message, session);
    }
  }

  static TaskPlan _nothing(bool yes) => const TaskPlan(result: '');

  /// Sohbeti bitiren sorunu hem yazar hem söyler.
  Future<void> _fail(String message, int session) async {
    if (session != _session) return;
    notice = message;
    if (feeling == Feeling.joy) feeling = Feeling.calm;
    try {
      await _speak(message, session);
    } catch (_) {
      // Ses de bozuksa yazısı ekranda duruyor.
    }
  }

  Future<void> stop() async {
    if (!_active) {
      if (resting) {
        resting = false;
        _set(TalkPhase.idle);
      }
      return;
    }
    if (_holding) {
      _stopLater = true;
      return;
    }
    _active = false;
    _session++;
    pending = null;
    talking = false;
    _set(TalkPhase.idle);
    await Future.wait([
      voice.cancelListening(),
      voice.stopSpeaking(),
      voice.release(),
    ]);
  }

  /// Bir söz duyana kadar dinler; sessizlikte yeniden dener. [silenceLimit]
  /// boyunca kimse konuşmazsa [resting] olur ve null döner.
  Future<String?> _listen(int session) async {
    Timer? timer;
    void waitForSpeech() {
      timer?.cancel();
      timer = Timer(silenceLimit, () {
        if (session != _session) return;
        resting = true;
        unawaited(voice.cancelListening());
      });
    }

    waitForSpeech();
    try {
      return await _listenUntilRest(session, waitForSpeech);
    } finally {
      timer?.cancel();
    }
  }

  Future<String?> _listenUntilRest(int session, void Function() onHeard) async {
    var hiccups = 0;
    while (session == _session && !resting && _due.isEmpty) {
      _hearing = false;
      _set(TalkPhase.listening);
      try {
        final text = await voice.listen(
          onPartial: (partial) {
            if (session != _session || phase != TalkPhase.listening) return;
            onHeard();
            _hearing = true;
            heard = partial;
            said = '';
            _set(phase);
          },
        );
        if (session != _session) return null;
        // Tam uyurken gelen söz kaybolmasın.
        if (text != null) resting = false;
        return text;
      } on VoiceException catch (e) {
        if (session != _session) return null;
        switch (e.kind) {
          case VoiceProblem.silence:
            hiccups = 0;
          case VoiceProblem.hiccup when ++hiccups < maxHiccups:
            break;
          default:
            rethrow;
        }
        await Future<void>.delayed(retryDelay);
      }
    }
    return null;
  }

  Future<void> _answer(ChatProvider provider, String text, int session) async {
    heard = text;
    said = '';
    if (localCommand(text) case final command?) {
      // Geçmişe girmez; yoksa model işlev çağırmadan "yaptım" demeyi öğrenir.
      feeling = Feeling.calm;
      await _doTask(command, session);
      return;
    }
    _set(TalkPhase.thinking);

    final question = UserSaid(text);
    final reply = await provider.reply(
      system: yakoSystem(planner.now()),
      messages: [..._history, question],
      tools: TaskPlanner.specs,
    );
    if (session != _session) return;
    if (reply.calls.isNotEmpty) return _doTasks(question, reply, session);

    final (mood, body) = splitFeeling(reply.text);
    if (forSpeech(body).isEmpty) {
      throw const ChatException('Boş bir cevap geldi. Bir daha sorar mısın?');
    }
    // Etiketiyle saklanır; yoksa model sonraki cevaplarda etiketi bırakır.
    _remember([question, YakoSaid(reply.text.trim())]);
    feeling = mood;
    await _say(body, session);
  }

  void _remember(List<ChatMessage> messages) {
    _history.addAll(messages);
    // Geçmiş hep kullanıcının sözüyle başlamalı; iş ve sonucu ayrılmamalı.
    while (_history.length > historyLimit ||
        (_history.isNotEmpty && _history.first is! UserSaid)) {
      _history.removeAt(0);
    }
  }

  Future<void> _doTasks(UserSaid question, ChatReply reply, int session) async {
    feeling = Feeling.calm;
    final results = <String>[];
    for (final call in reply.calls) {
      results.add(
        session == _session && _interrupt == null
            ? await _doTask(call, session)
            : 'Yarıda kaldı, yapılmadı',
      );
    }
    _remember([
      question,
      TasksDone(reply, results),
      YakoSaid('[sakin] ${said.isEmpty ? 'Tamam.' : said}'),
    ]);
  }

  /// İşi yapar ve yapay zekaya bildirilecek sonucu döndürür.
  Future<String> _doTask(ToolCall call, int session) async {
    try {
      if (planner.needsUnlock(call) && !await _hold(planner.phone.unlock)) {
        throw const TaskException('Bunun için önce telefonun kilidini aç.');
      }
      var plan = await planner.plan(call);
      if (plan.choice case final choice?) {
        final yes = await _ask(
          plan,
          choice.question,
          'Ücretli mi, ücretsiz mi?',
          choice.parse,
          session,
        );
        if (yes == null) {
          await _giveUp(session);
          return 'Kullanıcı seçmedi, yapılmadı';
        }
        plan = choice.then(yes);
      }
      if (plan.confirm != null && !await _confirm(plan, session)) {
        await _giveUp(session);
        return 'Kullanıcı onaylamadı, yapılmadı';
      }
      if (plan.before case final text?) {
        try {
          await _say(text, session);
        } on VoiceException {
          // Ses bozuk diye 112 ekranı gibi bir iş yarım kalmasın.
        }
      }
      // Kullanıcı bu arada uygulamadan çıktıysa arkasından iş yapma.
      if (session != _session) return 'Yarıda kaldı, yapılmadı';
      if (plan.run case final run?) {
        // Ardından konuşulacaksa kısa süre öne geçen ekran sohbeti kesmesin.
        plan.after == null ? await run() : await _hold(run);
      }
      if (plan.after case final text?) await _say(text, session);
      if (plan.rest && session == _session) resting = true;
      return plan.result;
    } on TaskException catch (e) {
      await _say(e.message, session);
      return 'Yapılamadı: ${e.message}';
    }
  }

  Future<void> _giveUp(int session) async {
    // Yeni komut beklemesin.
    if (_interrupt == null) await _say('Tamam, vazgeçtim.', session);
  }

  Future<T> _hold<T>(Future<T> Function() work) async {
    _holding = true;
    try {
      return await work();
    } finally {
      _holding = false;
      if (_stopLater) {
        _stopLater = false;
        await stop();
      }
    }
  }

  /// Sesle veya düğmeyle evet denirse true.
  Future<bool> _confirm(TaskPlan plan, int session) async =>
      await _ask(plan, plan.confirm!, 'Evet mi, hayır mı?', (text) {
        final consent = parseConsent(text);
        return consent == null
            ? null
            : consent
            ? Answer.yes
            : Answer.no;
      }, session) ??
      false;

  /// Soruyu sorar; vazgeçilirse veya cevap anlaşılmazsa null döner.
  Future<bool?> _ask(
    TaskPlan plan,
    String question,
    String again,
    Answer? Function(String) parse,
    int session,
  ) async {
    final decision = _decision = Completer<bool>();
    pending = plan;
    try {
      await _say(question, session, phase: TalkPhase.confirming);
      for (var tries = 0; tries < maxConsentTries; tries++) {
        if (session != _session) return false;
        if (decision.isCompleted) return await decision.future;
        String? answer;
        try {
          answer = await voice.listen(onPartial: (_) {});
        } on VoiceException catch (e) {
          if (e.kind == VoiceProblem.blocked) rethrow;
          await Future<void>.delayed(retryDelay);
          continue;
        }
        if (session != _session) return false;
        if (decision.isCompleted) return await decision.future;
        // Yoksa "112'yi ara" sözündeki "ara", sorulan aramayı onaylardı.
        if (answer != null && localCommand(answer) != null) {
          _interrupt = answer;
          return null;
        }
        final parsed = parse(answer ?? '');
        if (parsed != null) {
          return parsed == Answer.cancel ? null : parsed == Answer.yes;
        }
        if (tries < maxConsentTries - 1) {
          await _say(again, session, phase: TalkPhase.confirming);
        }
      }
      return decision.isCompleted ? await decision.future : null;
    } finally {
      _decision = null;
      if (session == _session) pending = null;
    }
  }

  Future<void> _say(
    String text,
    int session, {
    TalkPhase phase = TalkPhase.speaking,
  }) async {
    if (session != _session) return;
    said = forSpeech(text);
    await _speak(said, session, phase: phase);
  }

  Future<void> _speak(
    String text,
    int session, {
    TalkPhase phase = TalkPhase.speaking,
  }) async {
    mouth.value = null;
    talking = true;
    _set(phase);
    try {
      await voice.speak(
        text,
        onMouth: (level) {
          if (session == _session && !_disposed) mouth.value = level;
        },
      );
    } finally {
      if (session == _session) {
        talking = false;
        _set(phase);
      }
    }
  }

  void _set(TalkPhase next) {
    phase = next;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    planner.phone.onReminder = null;
    stop();
    _disposed = true;
    mouth.dispose();
    super.dispose();
  }
}

final _feelingTag = RegExp(r'^\s*\[(\p{L}+)\]\s*', unicode: true);

/// Cevabın başındaki "[neşe]" gibi duygu etiketini metinden ayırır.
@visibleForTesting
(Feeling, String) splitFeeling(String reply) {
  final tag = _feelingTag.firstMatch(reply);
  if (tag == null) return (Feeling.calm, reply);
  final feeling = switch (tag[1]!.toLowerCase()) {
    'neşe' => Feeling.joy,
    'dert' => Feeling.trouble,
    _ => Feeling.calm,
  };
  return (feeling, reply.substring(tag.end));
}

/// Seslendirmede tuhaf okunan biçim işaretlerini ve emojileri temizler.
@visibleForTesting
String forSpeech(String text) => text
    .replaceAll(RegExp(r'[*_`#]+'), '')
    .replaceAll(
      RegExp(r'[\p{Extended_Pictographic}\u{FE0F}\u{200D}]', unicode: true),
      '',
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
