import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

enum YakoEye { open, soft, wide, happy, closed }

enum YakoMouth { smile, grin, flat, small, oh }

/// karakter.js içindeki parametrelerin aynısı.
@immutable
class YakoLook {
  const YakoLook({
    this.eye = YakoEye.open,
    this.blink = 0,
    this.mouth = YakoMouth.smile,
    this.open = 0,
    this.glow = 0.4,
    this.look = Offset.zero,
    this.fin = 0,
    this.tilt = 0,
    this.squash = 0,
    this.mood = const Color(0xFF4DF3DC),
    this.brow = 0,
    this.aura = true,
  });

  final YakoEye eye;
  final double blink;
  final YakoMouth mouth;
  final double open;
  final double glow;
  final Offset look;
  final double fin;
  final double tilt;
  final double squash;
  final Color mood;
  final double brow;
  final bool aura;

  @override
  bool operator ==(Object other) =>
      other is YakoLook &&
      other.eye == eye &&
      other.blink == blink &&
      other.mouth == mouth &&
      other.open == open &&
      other.glow == glow &&
      other.look == look &&
      other.fin == fin &&
      other.tilt == tilt &&
      other.squash == squash &&
      other.mood == mood &&
      other.brow == brow &&
      other.aura == aura;

  @override
  int get hashCode => Object.hash(
    eye,
    blink,
    mouth,
    open,
    glow,
    look,
    fin,
    tilt,
    squash,
    mood,
    brow,
    aura,
  );
}

/// karakter.js çiziminin CustomPainter karşılığı (400 x 420 birimlik tuval).
class YakoPainter extends CustomPainter {
  const YakoPainter(this.p);

  final YakoLook p;

  static const _ink = Color(0xFF06223F);
  static const _spots = [
    (92.0, 262.0, 7.0),
    (108.0, 284.0, 9.0),
    (90.0, 300.0, 5.0),
    (116.0, 312.0, 6.0),
    (132.0, 334.0, 5.0),
    (308.0, 262.0, 7.0),
    (292.0, 284.0, 9.0),
    (310.0, 300.0, 5.0),
    (284.0, 312.0, 6.0),
    (268.0, 334.0, 5.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 400, size.height / 420);
    canvas
      ..save()
      ..translate(
        (size.width - 400 * scale) / 2,
        (size.height - 420 * scale) / 2,
      )
      ..scale(scale);

    if (p.aura) {
      _glowCircle(canvas, const Offset(200, 235), 230, 0.25 + 0.45 * p.glow);
    }

    canvas.save();
    _rotate(canvas, p.tilt, 200, 370);
    canvas
      ..translate(200, 385)
      ..scale(1 + p.squash * 0.06, 1 - p.squash * 0.07)
      ..translate(-200, -385);

    _fins(canvas);
    _body(canvas);
    _drawSpots(canvas);
    _eye(canvas, 148);
    _eye(canvas, 252);
    _drawMouth(canvas);
    _hat(canvas);

    canvas
      ..restore()
      ..restore();
  }

  void _fins(Canvas canvas) {
    final paint = Paint()..color = const Color(0xFF1787B4);
    canvas.save();
    _rotate(canvas, -p.fin * 38, 76, 270);
    canvas.drawPath(
      Path()
        ..moveTo(84, 240)
        ..cubicTo(40, 244, 14, 274, 20, 306)
        ..cubicTo(46, 312, 74, 304, 92, 286)
        ..close(),
      paint,
    );
    canvas
      ..restore()
      ..save();
    _rotate(canvas, p.fin * 38, 324, 270);
    canvas.drawPath(
      Path()
        ..moveTo(316, 240)
        ..cubicTo(360, 244, 386, 274, 380, 306)
        ..cubicTo(354, 312, 326, 304, 308, 286)
        ..close(),
      paint,
    );
    canvas.restore();
  }

  void _body(Canvas canvas) {
    final body = Path()
      ..moveTo(200, 86)
      ..cubicTo(286, 86, 340, 160, 340, 248)
      ..cubicTo(340, 318, 318, 352, 292, 372)
      ..quadraticBezierTo(276, 386, 258, 372)
      ..quadraticBezierTo(240, 356, 220, 374)
      ..quadraticBezierTo(200, 390, 180, 374)
      ..quadraticBezierTo(160, 356, 142, 372)
      ..quadraticBezierTo(124, 386, 108, 372)
      ..cubicTo(82, 352, 60, 318, 60, 248)
      ..cubicTo(60, 160, 114, 86, 200, 86)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF5BE0D0), Color(0xFF1FA3BF), Color(0xFF1361A6)],
          stops: [0, 0.55, 1],
        ).createShader(const Rect.fromLTRB(60, 86, 340, 382)),
    );
    // Karın ışığı: 84 x 56 yarıçaplı elips.
    canvas
      ..save()
      ..translate(200, 318)
      ..scale(84 / 56, 1);
    _glowCircle(canvas, Offset.zero, 56, 0.25 + 0.6 * p.glow);
    canvas.restore();
  }

  void _drawSpots(Canvas canvas) {
    final halo = Paint()..color = p.mood.withValues(alpha: 0.42 * p.glow);
    final dot = Paint()
      ..color = Color.lerp(
        const Color(0xFF2FA9BE),
        const Color(0xFFF2FFFB),
        p.glow.clamp(0, 1),
      )!;
    for (final (x, y, r) in _spots) {
      canvas
        ..drawCircle(Offset(x, y), r * 2.4, halo)
        ..drawCircle(Offset(x, y), r, dot);
    }
  }

  void _eye(Canvas canvas, double cx) {
    if (p.eye == YakoEye.happy) {
      canvas.drawPath(
        Path()
          ..moveTo(cx - 24, 232)
          ..quadraticBezierTo(cx, 200, cx + 24, 232),
        _stroke(_ink, 10),
      );
      return;
    }
    if (p.eye == YakoEye.closed) {
      canvas.drawPath(
        Path()
          ..moveTo(cx - 24, 224)
          ..quadraticBezierTo(cx, 246, cx + 24, 224),
        _stroke(_ink, 9),
      );
      return;
    }
    final (rx, fullRy) = switch (p.eye) {
      YakoEye.wide => (27.0, 36.0),
      YakoEye.soft => (25.0, 25.0),
      _ => (25.0, 32.0),
    };
    final ry = fullRy * math.max(0.06, 1 - p.blink);
    final x = cx + p.look.dx * 5;
    final y = 226 + p.look.dy * 4;
    canvas.drawOval(
      Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
      Paint()..color = _ink,
    );
    if (p.blink < 0.5) {
      canvas
        ..drawCircle(
          Offset(x + 8 + p.look.dx * 5, y - 11 + p.look.dy * 5),
          8.5,
          Paint()..color = const Color(0xFFFFFFFF),
        )
        ..drawCircle(
          Offset(x - 9 + p.look.dx * 4, y + 11 + p.look.dy * 3),
          4,
          Paint()..color = p.mood,
        );
    }
    if (p.brow != 0) {
      final browY = 182 + (cx < 200 ? -1 : 1) * p.brow * 7;
      canvas.drawLine(
        Offset(cx - 20, browY),
        Offset(cx + 20, browY),
        _stroke(const Color(0xFF0A3F6B), 7),
      );
    }
  }

  void _drawMouth(Canvas canvas) {
    final fill = Paint()..color = _ink;
    if (p.open > 0.08) {
      final h = 6 + p.open * 24;
      final w = 24 - p.open * 5;
      final oval = Rect.fromCenter(
        center: const Offset(200, 284),
        width: w * 2,
        height: h * 2,
      );
      canvas
        ..drawOval(oval, fill)
        ..save()
        ..clipPath(Path()..addOval(oval))
        ..drawOval(
          Rect.fromCenter(
            center: Offset(200, 290 + h * 0.6),
            width: 34,
            height: 26,
          ),
          Paint()..color = const Color(0xFFFF8A73),
        )
        ..restore();
      return;
    }
    final path = Path();
    switch (p.mouth) {
      case YakoMouth.oh:
        canvas.drawOval(
          Rect.fromCenter(
            center: const Offset(200, 284),
            width: 18,
            height: 22,
          ),
          fill,
        );
        return;
      case YakoMouth.smile:
        path
          ..moveTo(178, 276)
          ..quadraticBezierTo(200, 298, 222, 276);
      case YakoMouth.grin:
        path
          ..moveTo(170, 272)
          ..quadraticBezierTo(200, 312, 230, 272)
          ..close();
        canvas.drawPath(path, fill);
      case YakoMouth.flat:
        path
          ..moveTo(186, 284)
          ..lineTo(214, 284);
      case YakoMouth.small:
        path
          ..moveTo(188, 281)
          ..quadraticBezierTo(200, 290, 212, 281);
    }
    canvas.drawPath(path, _stroke(_ink, 8));
  }

  void _hat(Canvas canvas) {
    canvas
      ..drawPath(
        Path()
          ..moveTo(44, 158)
          ..cubicTo(40, 132, 92, 122, 112, 116)
          ..cubicTo(120, 56, 152, 28, 200, 28)
          ..cubicTo(248, 28, 280, 56, 288, 116)
          ..cubicTo(308, 122, 360, 132, 356, 158)
          ..cubicTo(352, 178, 300, 150, 200, 150)
          ..cubicTo(100, 150, 48, 178, 44, 158)
          ..close(),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFD54A), Color(0xFFF5A81C)],
          ).createShader(const Rect.fromLTRB(44, 28, 356, 166)),
      )
      ..drawPath(
        Path()
          ..moveTo(112, 116)
          ..cubicTo(150, 102, 250, 102, 288, 116)
          ..lineTo(289, 130)
          ..cubicTo(250, 116, 150, 116, 111, 130)
          ..close(),
        Paint()..color = const Color(0xFFD9850F),
      )
      ..drawPath(
        Path()
          ..moveTo(148, 72)
          ..cubicTo(156, 54, 170, 46, 186, 43),
        _stroke(const Color(0xFFFFF0B8), 8),
      );
  }

  void _glowCircle(Canvas canvas, Offset center, double radius, double alpha) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            p.mood.withValues(alpha: alpha.clamp(0, 1)),
            p.mood.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
  }

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static void _rotate(Canvas canvas, double degrees, double x, double y) {
    canvas
      ..translate(x, y)
      ..rotate(degrees * math.pi / 180)
      ..translate(-x, -y);
  }

  @override
  bool shouldRepaint(YakoPainter old) => old.p != p;
}
