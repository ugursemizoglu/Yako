import 'package:material_ui/material_ui.dart';

import '../notes/notes.dart';
import '../tasks/phone.dart';

/// Ayarlardaki "Hafıza" bölümü: Yako'nun aklında tuttukları.
class MemorySection extends StatefulWidget {
  const MemorySection({super.key, required this.memory});

  final Notes memory;

  @override
  State<MemorySection> createState() => _MemorySectionState();
}

class _MemorySectionState extends State<MemorySection> {
  List<Note> _facts = const [];
  String? _problem;

  @override
  void initState() {
    super.initState();
    _run(() async {});
  }

  Future<void> _run(Future<void> Function() work) async {
    String? problem;
    var facts = _facts;
    try {
      await work();
      facts = await widget.memory.all();
    } on TaskException catch (e) {
      problem = e.message;
    }
    if (!mounted) return;
    setState(() {
      _facts = facts;
      _problem = problem;
    });
  }

  Future<void> _forget(Note fact) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bunu unutayım mı?'),
        content: Text(fact.text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Unut'),
          ),
        ],
      ),
    );
    if (sure ?? false) await _run(() => widget.memory.remove(fact.id));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Hafıza', style: text.titleLarge),
        const SizedBox(height: 8),
        const Text(
          '"Bunu unutma, kızımın adı Elif" dersen Yako aklında tutar. Bu '
          'telefonda saklanır, ama sohbet ederken cevap için Google\'a da '
          'gönderilir.',
        ),
        const SizedBox(height: 8),
        if (_problem case final problem?)
          Text(problem, style: text.titleMedium)
        else if (_facts.isEmpty)
          Text('Henüz bir şey yok.', style: text.titleMedium),
        for (final fact in _facts.reversed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(fact.text),
            trailing: IconButton(
              tooltip: 'Unut',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _forget(fact),
            ),
          ),
      ],
    );
  }
}
