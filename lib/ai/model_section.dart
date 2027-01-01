import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'chat_provider.dart';
import 'local_model.dart';

/// Ayarlardaki "Telefondaki model" bölümü.
class ModelSection extends StatefulWidget {
  const ModelSection({super.key, required this.model});

  final LocalModel model;

  @override
  State<ModelSection> createState() => _ModelSectionState();
}

class _ModelSectionState extends State<ModelSection> {
  ModelStatus? _status;
  String? _problem;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _run(widget.model.status);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<ModelStatus> Function() work) async {
    _timer?.cancel();
    String? problem;
    ModelStatus? status;
    try {
      status = await work();
    } on ChatException catch (e) {
      problem = e.message;
    }
    if (!mounted) return;
    setState(() {
      _status = status ?? _status;
      _problem = problem;
    });
    if (const {
      ModelState.downloading,
      ModelState.waiting,
      ModelState.verifying,
    }.contains(_status?.state)) {
      _timer = Timer(
        const Duration(seconds: 1),
        () => _run(widget.model.status),
      );
    }
  }

  Future<void> _delete() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Model silinsin mi?'),
        content: const Text(
          'Telefonunda 2,5 GB yer açılır. İstersen sonra yeniden indirirsin; '
          'ders sohbeti Gemini ile sürer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (sure ?? false) await _run(widget.model.delete);
  }

  static String _gb(int bytes) =>
      (bytes / 1e9).toStringAsFixed(2).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Telefondaki model',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'İstersen ders sohbetini telefonuna inen Gemma 4 yapar; internet '
          'hakkın harcanmaz. 2,5 GB yer tutar, yalnızca Wi-Fi ile iner. Yavaş '
          'kalırsa dersin kalanı Gemini ile sürer. Diğer işler hep '
          'Gemini\'dedir.',
        ),
        const SizedBox(height: 12),
        ...switch (status?.state) {
          null => const [],
          ModelState.none || ModelState.failed => [
            if (status!.state == ModelState.failed)
              const Text('İndirme tamamlanamadı. Yeniden deneyebilirsin.'),
            FilledButton.tonalIcon(
              onPressed: () => _run(widget.model.download),
              icon: const Icon(Icons.download),
              label: const Text('Modeli indir (2,5 GB)'),
            ),
          ],
          ModelState.ready => [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ders sohbetinde kullan'),
              value: status!.use,
              onChanged: (on) => _run(() => widget.model.use(on)),
            ),
            TextButton(onPressed: _delete, child: const Text('Modeli sil')),
          ],
          ModelState.verifying => const [
            LinearProgressIndicator(),
            SizedBox(height: 8),
            Text('İndi, dosyayı denetliyorum.'),
          ],
          _ => [
            LinearProgressIndicator(
              value: status!.total == 0 ? null : status.done / status.total,
            ),
            const SizedBox(height: 8),
            Text(
              '${_gb(status.done)} / ${_gb(status.total)} GB'
              '${status.state == ModelState.waiting ? '. Wi-Fi bekliyorum.' : ''}',
            ),
            TextButton(
              onPressed: () => _run(widget.model.delete),
              child: const Text('İndirmeyi iptal et'),
            ),
          ],
        },
        if (_problem case final problem?)
          Semantics(liveRegion: true, child: Text(problem)),
      ],
    );
  }
}
