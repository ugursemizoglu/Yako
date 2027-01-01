import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ai/local_model.dart';
import '../backup/backup.dart';
import '../character/yako_mood.dart';
import '../character/yako_view.dart';
import '../lesson/lesson.dart';
import '../library/language.dart';
import '../library/library_screen.dart';
import '../settings/key_store.dart';
import '../settings/settings_screen.dart';
import '../tasks/phone.dart';
import '../wake/wake.dart';
import 'talk_controller.dart';

class TalkScreen extends StatefulWidget {
  const TalkScreen({
    super.key,
    required this.controller,
    required this.keyStore,
    required this.wake,
    required this.backup,
    required this.lessons,
    required this.model,
  });

  final TalkController controller;
  final KeyStore keyStore;
  final Wake wake;
  final Backup backup;
  final Lessons lessons;
  final LocalModel model;

  @override
  State<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends State<TalkScreen> {
  TalkController get controller => widget.controller;

  // İzin penceresi ekranı gizlemediği için onShow yeniden izin istetmez.
  late final AppLifecycleListener _lifecycle;

  bool _resting = false;
  bool _wakeReady = false;

  /// Kütüphane açıkken sohbet kendiliğinden başlamasın.
  bool _inLibrary = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: _onShow, onHide: controller.stop);
    controller.addListener(_passMicrophone);
    widget.wake.onWoken = _onWoken;
    controller.onStudy = _openLibrary;
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  @override
  void dispose() {
    widget.wake.onWoken = null;
    controller.onStudy = null;
    controller.removeListener(_passMicrophone);
    _lifecycle.dispose();
    super.dispose();
  }

  /// Yako uyuyunca mikrofonu "Hey Yako" beklemesine verir, uyanınca geri alır.
  Future<void> _passMicrophone() async {
    final resting = controller.resting && controller.phase == TalkPhase.idle;
    if (resting == _resting) return;
    _resting = resting;
    final ready = await widget.wake.rest(resting);
    if (mounted && resting == _resting) setState(() => _wakeReady = ready);
  }

  /// Sohbete başlar; bildirimden "Başla" dendiyse derse geçer.
  Future<void> _begin() async {
    Reminder? offer;
    try {
      offer = await controller.planner.phone.offered();
    } on TaskException {
      // Teklif okunamadıysa sohbet yine başlasın.
    }
    if (!mounted) return;
    if (Language.of(offer?.study) case final language?) {
      if (await _openLibrary(language, offer)) return;
      if (!mounted) return;
    }
    if (_visible) await controller.start();
  }

  /// Çağrılınca Kütüphane kapanır, sohbet başlar.
  void _onWoken() {
    if (_inLibrary) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else if (_visible) {
      _begin();
    }
  }

  /// Uygulama arkadan geliyorsa sohbeti [_onShow] başlatır.
  bool get _visible => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };

  void _onShow() {
    if (_inLibrary) return;
    // Yedek için açılan dosya ekranından ayarlara dönüldü.
    if (widget.backup.picking) {
      widget.backup.picking = false;
      return;
    }
    _begin();
  }

  /// Hafıza ve dosyalar "Hey Yako" ile kilidin üstünde açılan ekrandan
  /// görülmesin.
  Future<bool> _unlocked() async {
    final phone = controller.planner.phone;
    return !await phone.locked() || await phone.unlock();
  }

  /// Açıldıysa (kapanınca) true. [offer] üstlenilen ders teklifi.
  Future<bool> _openLibrary([Language? study, Reminder? offer]) async {
    if (_inLibrary || !await _unlocked() || !mounted) return false;
    if (_inLibrary) return true; // Kilit açılırken başka yoldan açıldı.
    _inLibrary = controller.studying = true;
    if (offer != null) {
      try {
        await controller.planner.phone.finish(offer.id);
      } on TaskException {
        // Bildirimi durur, ders yine açılır.
      }
    }
    await controller.stop();
    if (!mounted) return true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LibraryScreen(lessons: widget.lessons, study: study),
      ),
    );
    _inLibrary = controller.studying = false;
    // Ders ekranı kapanırken mikrofonu sohbetin elinden almasın.
    await widget.lessons.stop();
    unawaited(widget.lessons.closeChat?.call());
    if (mounted && _visible) await _begin();
    return true;
  }

  /// Ayarlardayken dinlemez; dönünce (belki yeni anahtarla) devam eder.
  Future<void> _openSettings() async {
    if (!await _unlocked() || !mounted) return;
    unawaited(controller.stop());
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          keyStore: widget.keyStore,
          wake: widget.wake,
          backup: widget.backup,
          memory: controller.planner.memory,
          lessons: widget.lessons.store,
          model: widget.model,
        ),
      ),
    );
    widget.backup.picking = false;
    if (mounted) await controller.start();
  }

  YakoMood get _mood => switch (controller.phase) {
    TalkPhase.idle => controller.resting ? YakoMood.sleeping : YakoMood.idle,
    TalkPhase.listening => YakoMood.listening,
    TalkPhase.thinking => YakoMood.thinking,
    TalkPhase.confirming => YakoMood.confirming,
    TalkPhase.speaking => switch (controller.feeling) {
      Feeling.calm => YakoMood.speaking,
      Feeling.joy => YakoMood.happy,
      Feeling.trouble => YakoMood.heartfelt,
    },
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Yako'),
        actions: [
          TextButton.icon(
            onPressed: _openLibrary,
            icon: const Icon(Icons.local_library_outlined),
            label: const Text('Kütüphane'),
          ),
          IconButton(
            tooltip: 'Ayarlar',
            icon: const Icon(Icons.settings),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Column(
            children: [
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: YakoView(
                    mood: _mood,
                    talking: controller.talking,
                    mouth: controller.mouth,
                    // Dertleşirken ışık dinlerken de lila kalır.
                    light: controller.feeling == Feeling.trouble ? lilac : null,
                  ),
                ),
              ),
              Expanded(flex: 2, child: _Words(controller: controller)),
              if (controller.phase == TalkPhase.confirming)
                _ConsentButtons(controller: controller)
              else
                _TalkButton(controller: controller, wakeReady: _wakeReady),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({required this.controller});

  final TalkController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final notice = controller.notice;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.heard.isNotEmpty)
            Text(
              controller.heard,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (controller.said.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              controller.said,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
          ],
          if (controller.pending?.detail case final detail?) ...[
            const SizedBox(height: 8),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(color: yellow),
            ),
          ],
          if (notice != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                notice,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: const Color(0xFFFFD54A),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TalkButton extends StatelessWidget {
  const _TalkButton({required this.controller, required this.wakeReady});

  final TalkController controller;
  final bool wakeReady;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (controller.phase) {
      TalkPhase.idle when controller.resting && wakeReady => (
        Icons.mic,
        '"Hey Yako" de veya bas',
      ),
      TalkPhase.idle => (Icons.mic, 'Dinlemem için bas'),
      TalkPhase.listening => (Icons.pause, 'Dinliyorum, ara vermek için bas'),
      TalkPhase.thinking => (Icons.more_horiz, 'Düşünüyorum'),
      TalkPhase.confirming => (Icons.close, 'Vazgeç'),
      TalkPhase.speaking => (Icons.stop, 'Susturmak için bas'),
    };
    return Column(
      children: [
        SizedBox.square(
          dimension: 88,
          child: IconButton.filled(
            tooltip: label,
            iconSize: 40,
            onPressed: controller.phase == TalkPhase.thinking
                ? null
                : controller.press,
            icon: Icon(icon),
          ),
        ),
        const SizedBox(height: 10),
        ExcludeSemantics(child: Text(label)),
      ],
    );
  }
}

/// Arama ve mesajdan önce; sesle "evet" veya "hayır" da denebilir.
class _ConsentButtons extends StatelessWidget {
  const _ConsentButtons({required this.controller});

  final TalkController controller;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(64),
            ),
            onPressed: () => controller.decide(false),
            child: Text(controller.pending?.choice?.no ?? 'Vazgeç'),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(64),
              backgroundColor: yellow,
              foregroundColor: const Color(0xFF06223F),
            ),
            onPressed: () => controller.decide(true),
            child: Text(controller.pending?.choice?.yes ?? 'Evet'),
          ),
        ),
      ],
    ),
  );
}
