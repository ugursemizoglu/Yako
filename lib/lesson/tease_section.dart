import 'package:material_ui/material_ui.dart';

import '../tasks/phone.dart';
import 'lesson_store.dart';
import 'teaser.dart';

/// Ayarlardaki "Derste takılma" bölümü.
class TeaseSection extends StatefulWidget {
  const TeaseSection({super.key, required this.store});

  final LessonStore store;

  @override
  State<TeaseSection> createState() => _TeaseSectionState();
}

class _TeaseSectionState extends State<TeaseSection> {
  TeaseLevel? _level;
  String? _problem;

  @override
  void initState() {
    super.initState();
    widget.store.tease().then((level) {
      if (mounted) setState(() => _level = level);
    });
  }

  Future<void> _set(TeaseLevel level) async {
    String? problem;
    try {
      await widget.store.setTease(level);
    } on TaskException catch (e) {
      problem = e.message;
    }
    if (!mounted) return;
    setState(() {
      if (problem == null) _level = level;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Derste takılma', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text(
        'Aynı kelime ikinci kez yanlış çıkınca Yako bazen kelimeye takılır, '
        'sonra doğrusunu söyler. Derste "Dalga geçme" dersen o ders susar.',
      ),
      const SizedBox(height: 12),
      SegmentedButton<TeaseLevel>(
        showSelectedIcon: false,
        emptySelectionAllowed: true,
        segments: [
          for (final l in TeaseLevel.values)
            ButtonSegment(value: l, label: Text(l.title)),
        ],
        selected: {?_level},
        onSelectionChanged: (s) {
          if (s.isNotEmpty) _set(s.single);
        },
      ),
      if (_problem case final problem?) Text(problem),
    ],
  );
}
