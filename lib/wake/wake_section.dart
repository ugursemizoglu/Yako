import 'package:material_ui/material_ui.dart';

import 'wake.dart';

/// Ayarlardaki "Hey Yako" bölümü.
class WakeSection extends StatefulWidget {
  const WakeSection({super.key, required this.wake});

  final Wake wake;

  @override
  State<WakeSection> createState() => _WakeSectionState();
}

class _WakeSectionState extends State<WakeSection> {
  WakeStatus _status = const WakeStatus();
  bool _micRefused = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // İzin ekranından dönünce durum tazelenir.
    _lifecycle = AppLifecycleListener(
      onResume: () => _show(widget.wake.status()),
    );
    _show(widget.wake.status());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _show(Future<WakeStatus> next) async {
    final status = await next;
    if (!mounted) return;
    setState(() {
      _status = status;
      if (status.mic) _micRefused = false;
    });
  }

  Future<void> _toggle(bool on) async {
    await _show(on ? widget.wake.enable() : widget.wake.disable());
    if (mounted) setState(() => _micRefused = on && !_status.mic);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('"Hey Yako" deyince açıl', style: text.titleLarge),
          subtitle: const Text(
            'Uygulama kapalıyken mikrofon açık kalır ama ses yalnızca telefonda '
            'işlenir, kaydedilmez. "Hey Yakamoz" da olur. Ekran kilitliyken de '
            'açılır. Pil biraz daha çabuk biter.',
          ),
          value: _status.enabled,
          onChanged: _toggle,
        ),
        if (_micRefused)
          const Text(
            'Bunun için mikrofon izni gerekiyor. Telefonun ayarlarından Yako '
            'uygulamasına mikrofon izni verebilirsin.',
          ),
        if (_status.enabled && !_status.canOpen) ...[
          const SizedBox(height: 8),
          const Text(
            'Son bir adım kaldı: Yako\'nun kendini açabilmesi için açılan '
            'ekranda Yako\'yu bulup izin ver, sonra buraya dön.',
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: widget.wake.openPermission,
            child: const Text('İzin ekranını aç'),
          ),
        ],
        const SizedBox(height: 24),
        Text('Yan tuşla açıl', style: text.titleLarge),
        const SizedBox(height: 8),
        if (_status.assistant)
          const Text('Hazır. Yan tuşa basılı tutunca Yako açılır.')
        else ...[
          const Text(
            'Video yüksek sesle çalarken Yako seni duyamayabilir. Yako\'yu '
            'telefonun dijital asistanı seçersen yan tuşa basılı tutunca '
            'açılır. Yan tuş şimdiki asistanın yerine Yako\'yu açar.',
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: widget.wake.openAssistant,
            child: const Text('Asistan ayarını aç'),
          ),
        ],
      ],
    );
  }
}
