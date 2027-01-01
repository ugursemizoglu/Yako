import 'package:material_ui/material_ui.dart';

import 'backup.dart';

/// Ayarlardaki "Yedek" bölümü.
class BackupSection extends StatefulWidget {
  const BackupSection({super.key, required this.backup});

  final Backup backup;

  @override
  State<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<BackupSection> {
  bool _busy = false;
  String? _result;

  Future<void> _run(Future<String?> Function() work) async {
    setState(() {
      _busy = true;
      _result = null;
    });
    final result = await work();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Yedek', style: text.titleLarge),
        const SizedBox(height: 8),
        const Text(
          'Hatırlatmaların, notların, listelerin, çalıştığın kelimeler ve Yako\'nun hafızası seçtiğin '
          'yere bir dosya olarak kaydedilir. Dosya şifresizdir, açan okuyabilir. Gemini anahtarın yedeğe girmez. Geri '
          'yüklerken telefondakiler silinmez.',
        ),
        const SizedBox(height: 16),
        FilledButton.tonal(
          onPressed: _busy ? null : () => _run(widget.backup.save),
          child: const Text('Yedek al'),
        ),
        TextButton(
          onPressed: _busy ? null : () => _run(widget.backup.restore),
          child: const Text('Yedekten geri yükle'),
        ),
        if (_result case final result?) ...[
          const SizedBox(height: 8),
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(result, style: text.titleMedium),
          ),
        ],
      ],
    );
  }
}
