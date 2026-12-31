import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yako/character/mood_screen.dart';
import 'package:yako/character/yako_mood.dart';
import 'package:yako/character/yako_painter.dart';
import 'package:yako/character/yako_view.dart';

void main() {
  YakoLook look(WidgetTester tester) =>
      (tester
                  .widget<CustomPaint>(
                    find.descendant(
                      of: find.byType(YakoView),
                      matching: find.byType(CustomPaint),
                    ),
                  )
                  .painter!
              as YakoPainter)
          .p;

  Future<void> show(
    WidgetTester tester,
    YakoMood mood, {
    bool talking = false,
    ValueListenable<double?>? mouth,
  }) => tester.pumpWidget(
    MaterialApp(
      home: YakoView(mood: mood, talking: talking, mouth: mouth),
    ),
  );

  Future<void> run(WidgetTester tester, double seconds) async {
    for (var i = 0; i < seconds * 50; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  test('sekiz halin duruşu birbirinden farklı', () {
    final looks = {for (final m in YakoMood.values) poseFor(m, 0)};
    expect(looks, hasLength(8));
    expect(poseFor(YakoMood.confirming, 0).mood, yellow);
    expect(poseFor(YakoMood.heartfelt, 0).mood, lilac);
  });

  testWidgets('göz kırpar', (tester) async {
    await show(tester, YakoMood.idle);
    var closed = 0, open = 0;
    for (var i = 0; i < 500; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      look(tester).blink > 0.8 ? closed++ : open++;
    }
    expect(closed, greaterThan(4));
    expect(open, greaterThan(400));
  });

  testWidgets('hal değişince yumuşak geçer', (tester) async {
    await show(tester, YakoMood.idle);
    await run(tester, 1);
    await show(tester, YakoMood.confirming);
    await run(tester, 0.14);
    expect(look(tester).mood, isNot(anyOf(turquoise, yellow)));
    await run(tester, 2);
    expect(look(tester).mouth, YakoMouth.oh);
    expect(look(tester).mood.b, closeTo(yellow.b, 0.01));

    await show(tester, YakoMood.heartfelt);
    await run(tester, 1);
    expect(look(tester).brow, 0);
  });

  testWidgets('ağız sesi izler, susunca kapanır', (tester) async {
    final mouth = ValueNotifier<double?>(0.9);
    await show(tester, YakoMood.speaking, talking: true, mouth: mouth);
    await run(tester, 0.5);
    expect(look(tester).open, closeTo(0.9, 0.05));
    mouth.value = 0;
    await run(tester, 0.5);
    expect(look(tester).open, lessThan(0.05));

    mouth.value = null; // Ses bilgisi yoksa kendi ritmi.
    final seen = <double>{};
    for (var i = 0; i < 30; i++) {
      await run(tester, 0.04);
      seen.add((look(tester).open * 10).roundToDouble());
    }
    expect(seen.length, greaterThan(3));
    await show(tester, YakoMood.listening, mouth: mouth);
    await run(tester, 0.5);
    expect(look(tester).open, lessThan(0.05));
  });

  testWidgets('boşta kalınca uyur, seslenince uyanır', (tester) async {
    await show(tester, YakoMood.idle);
    await run(tester, YakoView.sleepAfter - 1);
    expect(look(tester).eye, YakoEye.open);
    await run(tester, 2);
    expect(look(tester).eye, YakoEye.closed);
    await show(tester, YakoMood.listening);
    await run(tester, 0.3);
    expect(look(tester).eye, YakoEye.wide);
  });

  testWidgets('haller ekranı küçük telefona sığar', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 560)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MoodScreen()));
    for (final mood in YakoMood.values) {
      await tester.tap(find.text(mood.label));
      await run(tester, 0.4);
      expect(look(tester).eye, poseFor(mood, 0).eye);
    }
    expect(tester.takeException(), isNull);
  });
}
