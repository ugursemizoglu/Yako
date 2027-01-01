import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../character/yako_mood.dart';
import '../character/yako_view.dart';
import '../tasks/phone.dart';
import 'chat.dart';
import 'compare.dart';
import 'lesson.dart';
import 'method.dart' as method;

class LessonScreen extends StatefulWidget {
  const LessonScreen({super.key, required this.lesson, this.autoStart = false});

  final Lesson lesson;

  /// Sesle açıldıysa doğrudan gölgelemeyle başlar.
  final bool autoStart;

  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  Lesson get lesson => widget.lesson;
  late final AppLifecycleListener _lifecycle;

  /// Tekrar listesindeki kelimeler.
  Set<String> _saved = const {};

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: lesson.pause);
    _loadSaved();
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => lesson.start(LessonMode.shadow),
      );
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    lesson.dispose();
    super.dispose();
  }

  Future<void> _loadSaved() async {
    try {
      final words = await lesson.store.words();
      if (!mounted) return;
      setState(
        () => _saved = {
          for (final w in words)
            if (w.language == lesson.language) w.word,
        },
      );
    } on TaskException {
      // Ders sırasında kaydederken söylenir.
    }
  }

  Future<void> _toggle(String word) async {
    try {
      await lesson.toggle(word);
    } on TaskException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
    await _loadSaved();
  }

  Future<void> _emergency() async {
    try {
      await lesson.press(LessonCommand.emergency);
    } on TaskException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  YakoMood get _mood => switch (lesson.phase) {
    LessonPhase.listening => YakoMood.listening,
    LessonPhase.thinking => YakoMood.thinking,
    _ when lesson.turn?.kind == TurnKind.help => YakoMood.heartfelt,
    LessonPhase.speaking =>
      lesson.praised || lesson.teased ? YakoMood.happy : YakoMood.speaking,
    LessonPhase.done => YakoMood.happy,
    _ => YakoMood.idle,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lesson,
    builder: (context, _) {
      final theme = Theme.of(context);
      return Scaffold(
        appBar: AppBar(
          title: Text(lesson.title),
          actions: [
            TextButton(onPressed: _emergency, child: const Text('112')),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                flex: 2,
                child: YakoView(
                  mood: _mood,
                  talking: lesson.phase == LessonPhase.speaking,
                ),
              ),
              Expanded(
                flex: 3,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _words(theme),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: _controls(theme),
              ),
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _words(ThemeData theme) {
    final line = lesson.line;
    final center = theme.textTheme.titleMedium;
    return [
      if (lesson.phase == LessonPhase.done)
        Text(
          lesson.practised == 0
              ? 'Ders bitti.'
              : '${lesson.practised} cümle çalıştın.',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        )
      else if (lesson.chatting) ...[
        Text(
          'Sohbet',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        if (lesson.turn case final turn? when !turn.isTurkish) ...[
          const SizedBox(height: 8),
          Text(
            turn.text,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
          ),
        ],
        if (lesson.heard.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Duyduğum: ${lesson.heard}',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ] else if (line != null) ...[
        Text(
          '${line.review == null ? '' : 'Tekrar · '}'
          '${line.step == method.Step.shadow ? '' : '${line.step.title} · '}'
          '${lesson.index + 1} / ${lesson.lines.length}',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        if (line.step == method.Step.retell)
          // Yazı görünürse anlatmak okumaya döner.
          Text(
            '${line.parts.length} cümle dinle, sonra kendi cümlelerinle anlat.',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
          )
        else
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final (i, word) in line.text.split(RegExp(r'\s+')).indexed)
                _word(theme, word, lesson.result?.states.elementAtOrNull(i)),
            ],
          ),
        if (line.meaning case final meaning?) ...[
          const SizedBox(height: 4),
          Text(
            meaning,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
        ],
        const SizedBox(height: 4),
        if (line.step != method.Step.retell)
          Text(
            'Bilmediğin kelimeye dokun, sonra sorayım.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        if (lesson.heard.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Duyduğum: ${lesson.heard}',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
      if (lesson.said.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(lesson.said, textAlign: TextAlign.center, style: center),
      ],
      for (final (text, meaning) in lesson.summary) ...[
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        Text(
          meaning,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge,
        ),
      ],
      if (lesson.hard.isNotEmpty && lesson.phase == LessonPhase.done) ...[
        const SizedBox(height: 12),
        Text(
          'Tekrar sorulacak: ${lesson.hard.join(', ')}',
          textAlign: TextAlign.center,
          style: center,
        ),
      ],
      if (lesson.notice case final notice?) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(
            notice,
            textAlign: TextAlign.center,
            style: center?.copyWith(color: yellow),
          ),
        ),
      ],
    ];
  }

  Widget _word(ThemeData theme, String word, WordState? state) {
    final saved = _saved.contains(plainWord(word));
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _toggle(word),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Text(
          word,
          semanticsLabel: switch (state) {
            WordState.wrong => '$word, yanlış',
            WordState.missing => '$word, eksik',
            _ => null,
          },
          style: theme.textTheme.headlineSmall?.copyWith(
            color: switch (state) {
              WordState.right => const Color(0xFF7BE0A4),
              WordState.wrong || WordState.missing => yellow,
              null => null,
            },
            decoration: saved ? TextDecoration.underline : null,
          ),
        ),
      ),
    );
  }

  Widget _controls(ThemeData theme) {
    Widget button(String text, IconData icon, LessonCommand command) =>
        TextButton.icon(
          onPressed: () => unawaited(lesson.press(command)),
          icon: Icon(icon),
          label: Text(text),
        );
    return switch (lesson.phase) {
      LessonPhase.done => FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Kütüphaneye dön'),
      ),
      LessonPhase.ready || LessonPhase.paused => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (lesson.chat == null)
                FilledButton.tonalIcon(
                  onPressed: () => lesson.start(LessonMode.listen),
                  icon: const Icon(Icons.headphones),
                  label: const Text('Yalnızca dinle'),
                ),
              FilledButton.icon(
                onPressed: () => lesson.start(LessonMode.shadow),
                icon: const Icon(Icons.mic),
                label: Text(
                  lesson.phase == LessonPhase.paused
                      ? 'Devam et'
                      : lesson.chat == null
                      ? 'Tekrarla'
                      : 'Başla',
                ),
              ),
            ],
          ),
          if (lesson.phase == LessonPhase.paused)
            button('Dersi bitir', Icons.stop, LessonCommand.finish),
        ],
      ),
      _ => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (lesson.teased && !lesson.teaser.muted)
            button('Dalga geçme', Icons.sentiment_neutral, LessonCommand.mute),
          if (lesson.chatting)
            FilledButton.tonalIcon(
              onPressed: () => unawaited(lesson.press(LessonCommand.turkish)),
              icon: const Icon(Icons.translate),
              label: const Text('Türkçe söyle'),
            ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              button('Yeniden', Icons.replay, LessonCommand.repeat),
              button('Yavaş', Icons.slow_motion_video, LessonCommand.slower),
              if (!lesson.chatting)
                button('Geç', Icons.skip_next, LessonCommand.skip),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                onPressed: lesson.pause,
                icon: const Icon(Icons.pause),
                label: const Text('Ara ver'),
              ),
              button('Dersi bitir', Icons.stop, LessonCommand.finish),
            ],
          ),
        ],
      ),
    };
  }
}
