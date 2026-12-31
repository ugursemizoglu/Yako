import 'dart:math' as math;
import 'dart:ui';

import 'yako_painter.dart';

/// Yako'nun sekiz hali.
enum YakoMood {
  idle('Boşta'),
  listening('Dinliyor'),
  thinking('Düşünüyor'),
  speaking('Konuşuyor'),
  confirming('Onay istiyor'),
  happy('Seviniyor'),
  heartfelt('Dertleşiyor'),
  sleeping('Uyuyor');

  const YakoMood(this.label);

  final String label;
}

const turquoise = Color(0xFF4DF3DC);
const yellow = Color(0xFFFFD54A);
const lilac = Color(0xFFC9A7FF);

/// [mood] halinin [t]. saniyedeki duruşu. Göz kırpma ve ağız ayrıca eklenir.
YakoLook poseFor(YakoMood mood, double t, {Color? light}) {
  double wave(double speed, [double shift = 0]) => math.sin(t * speed + shift);

  return switch (mood) {
    YakoMood.idle => YakoLook(
      glow: 0.4 + 0.06 * wave(1.6),
      look: Offset(0.7 * wave(0.5), 0.3 * wave(0.37, 1)),
      fin: 0.15 + 0.12 * wave(1.6),
      tilt: 1.5 * wave(0.8),
      squash: 0.25 * wave(1.6),
      mood: light ?? turquoise,
    ),
    YakoMood.listening => YakoLook(
      eye: YakoEye.wide,
      mouth: YakoMouth.small,
      glow: 0.8 + 0.15 * wave(3.5),
      look: Offset(0.2 * wave(0.9), 0),
      fin: 0.35 + 0.08 * wave(2),
      tilt: 4 + wave(1.2),
      squash: 0.15 * wave(2),
      mood: light ?? turquoise,
    ),
    YakoMood.thinking => YakoLook(
      mouth: YakoMouth.flat,
      glow: 0.45 + 0.2 * wave(2.5),
      look: Offset(0.9 * wave(1.1), -1),
      fin: 0.1 + 0.05 * wave(1.6),
      tilt: 4 * wave(1.1),
      squash: 0.15 * wave(1.6),
      brow: 0.5,
      mood: light ?? turquoise,
    ),
    YakoMood.speaking => YakoLook(
      glow: 0.65 + 0.1 * wave(3),
      look: Offset(0.25 * wave(0.7), 0),
      fin: 0.35 + 0.25 * wave(3.2),
      tilt: 2.5 * wave(1.7),
      squash: 0.25 * wave(3.2),
      mood: light ?? turquoise,
    ),
    YakoMood.confirming => YakoLook(
      mouth: YakoMouth.oh,
      glow: 0.8 + 0.2 * wave(2.2),
      fin: 0.55 + 0.05 * wave(2.2),
      tilt: 6 + 0.8 * wave(1.1),
      squash: 0.1 * wave(1.6),
      brow: 0.7,
      mood: light ?? yellow,
    ),
    YakoMood.happy => YakoLook(
      eye: YakoEye.happy,
      mouth: YakoMouth.grin,
      glow: 0.95 + 0.05 * wave(6),
      fin: 0.55 + 0.45 * wave(9),
      tilt: 5 * wave(4.5),
      squash: 0.8 * wave(9),
      mood: light ?? turquoise,
    ),
    YakoMood.heartfelt => YakoLook(
      eye: YakoEye.soft,
      mouth: YakoMouth.small,
      glow: 0.6 + 0.1 * wave(1.1),
      look: const Offset(0, 0.2),
      fin: 0.1 + 0.05 * wave(1.1),
      tilt: -4 + wave(0.7),
      squash: 0.2 * wave(1.1),
      mood: light ?? lilac,
    ),
    YakoMood.sleeping => YakoLook(
      eye: YakoEye.closed,
      mouth: YakoMouth.small,
      glow: 0.14 + 0.08 * wave(0.9),
      tilt: 6 + 0.8 * wave(0.45),
      squash: 0.5 + 0.45 * wave(0.9),
      mood: light ?? turquoise,
    ),
  };
}

/// Göz kapağı: 0 açık, 1 kapalı. İki ayrı ritim kırpmayı düzensiz gösterir.
double blinkAt(double t) =>
    math.max(blinkPulse(t % 4.3 - 2), blinkPulse(t % 7.1 - 5));

/// [since] saniye önce başlayan tek bir kırpma.
double blinkPulse(double since) => since < 0 || since > blinkSeconds
    ? 0
    : math.sin(since / blinkSeconds * math.pi);

const blinkSeconds = 0.18;

/// Gerçek ses bilgisi gelmezse konuşurken kullanılan ağız hareketi.
double mumbleAt(double t) =>
    (0.4 + 0.35 * math.sin(t * 13) + 0.25 * math.sin(t * 7.3 + 1)).clamp(0, 1);
