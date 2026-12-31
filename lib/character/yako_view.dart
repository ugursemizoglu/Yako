import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'yako_mood.dart';
import 'yako_painter.dart';

/// Canlı Yako: halden hale yumuşak geçer, gözünü kırpar, konuşurken ağzı oynar.
class YakoView extends StatefulWidget {
  const YakoView({
    super.key,
    required this.mood,
    this.talking = false,
    this.mouth,
    this.light,
  });

  /// Boştayken bu kadar saniye sonra uykuya dalar.
  static const sleepAfter = 20.0;

  final YakoMood mood;
  final bool talking;

  /// Sesin o anki açıklığı (0-1); null ise ağız kendi ritmiyle oynar.
  final ValueListenable<double?>? mouth;

  /// Halin kendi ışığı yerine kullanılacak renk.
  final Color? light;

  @override
  State<YakoView> createState() => _YakoViewState();
}

class _YakoViewState extends State<YakoView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final ValueNotifier<YakoLook> _look;

  /// Şu an çizilen hal; yenisine göz kırparken geçilir.
  late YakoMood _shown = widget.mood;
  double _time = 0;
  double _calmSince = 0;
  double _changedAt = double.negativeInfinity;
  double _open = 0;

  @override
  void initState() {
    super.initState();
    _look = ValueNotifier(poseFor(_shown, 0, light: widget.light));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Hareketi azaltmak isteyenlere yalnızca duruşlar gösterilir.
    if (MediaQuery.disableAnimationsOf(context)) {
      _ticker.stop();
      _showStill();
    } else if (!_ticker.isActive) {
      _time = 0;
      _calmSince = 0;
      _changedAt = double.negativeInfinity;
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(YakoView old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood) _calmSince = _time;
    if (!_ticker.isActive) _showStill();
  }

  void _showStill() {
    _shown = widget.mood;
    _look.value = _compose(
      poseFor(_shown, 0, light: widget.light),
      open: widget.talking ? 0.5 : 0,
    );
  }

  void _tick(Duration elapsed) {
    final now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    // 120 Hz ekranda iki karede bir çizmek yeter; pili korur.
    if (now > _time && now - _time < 0.012) return;
    final dt = (now - _time).clamp(0.0, 0.1);
    _time = now;

    final asleep =
        widget.mood == YakoMood.idle && now - _calmSince > YakoView.sleepAfter;
    final wanted = asleep ? YakoMood.sleeping : widget.mood;
    if (wanted != _shown && now - _changedAt > blinkSeconds) _changedAt = now;
    if (now - _changedAt >= blinkSeconds / 2) _shown = wanted;

    final target = widget.talking ? widget.mouth?.value ?? mumbleAt(now) : 0.0;
    _open += (target - _open) * _ease(dt, 25);

    _look.value = _compose(
      poseFor(_shown, now, light: widget.light),
      from: _look.value,
      step: _ease(dt, 12),
      blink: math.max(blinkAt(now), blinkPulse(now - _changedAt)),
      open: _open,
    );
  }

  static double _ease(double dt, double speed) => 1 - math.exp(-dt * speed);

  static YakoLook _compose(
    YakoLook to, {
    YakoLook? from,
    double step = 1,
    double blink = 0,
    double open = 0,
  }) {
    final a = from ?? to;
    double mix(double x, double y) => x + (y - x) * step;
    return YakoLook(
      eye: to.eye,
      mouth: to.mouth,
      blink: blink,
      open: open,
      glow: mix(a.glow, to.glow),
      look: Offset.lerp(a.look, to.look, step)!,
      fin: mix(a.fin, to.fin),
      tilt: mix(a.tilt, to.tilt),
      squash: mix(a.squash, to.squash),
      brow: to.brow, // Sıfıra yaklaşan kaş çizilmeye devam ederdi.
      mood: Color.lerp(a.mood, to.mood, step)!,
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _look.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ValueListenableBuilder(
      valueListenable: _look,
      builder: (_, look, _) =>
          CustomPaint(painter: YakoPainter(look), size: Size.infinite),
    ),
  );
}
