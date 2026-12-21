import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/weather_icons.dart';

Widget icon(WeatherGlyph glyph, {bool night = false, bool animate = true, double size = 120, Key? key}) =>
    Center(child: AnimatedWeatherIcon(key: key, glyph: glyph, night: night, animate: animate, size: size));

/// The ten drawings: each glyph by day and at night.
final drawings = [
  for (final g in WeatherGlyph.values) ...[(g, false), (g, true)],
];

/// The icon's layers: one CustomPaint each.
List<RenderCustomPaint> layers(WidgetTester t) => t
    .renderObjectList<RenderCustomPaint>(
      find.descendant(of: find.byType(AnimatedWeatherIcon), matching: find.byType(CustomPaint)),
    )
    .toList();

/// Where every moving layer is: its turn, its shift and its opacity.
List<Object> motion(WidgetTester t) => [
  for (final r in t.widgetList<RotationTransition>(find.byType(RotationTransition))) r.turns.value,
  for (final s in t.widgetList<SlideTransition>(find.byType(SlideTransition))) s.position.value,
  for (final f in t.widgetList<FadeTransition>(find.byType(FadeTransition))) f.opacity.value,
];

void main() {
  test('15 HA conditions → 5 glyphs', () {
    const m = {
      'sunny': WeatherGlyph.clear, 'clear-night': WeatherGlyph.clear,
      'partlycloudy': WeatherGlyph.partlyCloudy, 'windy': WeatherGlyph.partlyCloudy,
      'cloudy': WeatherGlyph.cloudy, 'fog': WeatherGlyph.cloudy, 'windy-variant': WeatherGlyph.cloudy, 'exceptional': WeatherGlyph.cloudy,
      'rainy': WeatherGlyph.rain, 'pouring': WeatherGlyph.rain, 'lightning': WeatherGlyph.rain, 'lightning-rainy': WeatherGlyph.rain, 'hail': WeatherGlyph.rain,
      'snowy': WeatherGlyph.snow, 'snowy-rainy': WeatherGlyph.snow,
    };
    m.forEach((c, g) => expect(weatherGlyph(c), g, reason: c));
    expect(weatherGlyph('unavailable'), isNull);
  });

  testWidgets('all 10 drawings paint', (t) async {
    for (final (glyph, night) in drawings) {
      await t.pumpWidget(icon(glyph, night: night, key: ValueKey((glyph, night))));
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull, reason: '$glyph, night: $night');
    }
  });

  testWidgets('still unless asked', (t) async {
    for (final (glyph, night) in drawings) {
      final key = ValueKey((glyph, night));
      await t.pumpWidget(icon(glyph, night: night, animate: false, key: key));
      await t.pump();
      expect(t.binding.hasScheduledFrame, isFalse, reason: '$glyph, night: $night');
      final still = motion(t);
      await t.pump(const Duration(seconds: 5));
      expect(motion(t), still, reason: '$glyph, night: $night');

      await t.pumpWidget(icon(glyph, night: night, animate: true, key: key));
      expect(t.binding.hasScheduledFrame, isTrue, reason: '$glyph, night: $night');
      await t.pump();
      await t.pump(const Duration(milliseconds: 700));
      expect(motion(t), isNot(still), reason: '$glyph, night: $night');

      await t.pumpWidget(icon(glyph, night: night, animate: false, key: key));
      await t.pump();
      expect(t.binding.hasScheduledFrame, isFalse, reason: '$glyph, night: $night');
    }
  });

  testWidgets('the rays turn once in 40 s, and the moon not at all', (t) async {
    for (final glyph in [WeatherGlyph.clear, WeatherGlyph.partlyCloudy]) {
      await t.pumpWidget(icon(glyph, key: ValueKey(glyph)));
      final turns = t.widget<RotationTransition>(find.byType(RotationTransition)).turns;
      await t.pump(); // the ticker's first frame: time 0
      expect(turns.value, 0, reason: '$glyph');
      await t.pump(const Duration(seconds: 10));
      expect(turns.value, moreOrLessEquals(.25), reason: '$glyph');
      await t.pump(const Duration(seconds: 20));
      expect(turns.value, moreOrLessEquals(.75), reason: '$glyph');

      await t.pumpWidget(icon(glyph, night: true, key: ValueKey((glyph, true))));
      expect(find.byType(RotationTransition), findsNothing, reason: '$glyph at night');
    }
  });

  testWidgets('each layer is painted once, then only turned, moved or faded', (t) async {
    const count = {
      (WeatherGlyph.clear, false): 2, // rays, sun
      (WeatherGlyph.clear, true): 4, // moon, three stars
      (WeatherGlyph.partlyCloudy, false): 3, // rays, sun, cloud
      (WeatherGlyph.partlyCloudy, true): 3, // moon, star, cloud
      (WeatherGlyph.cloudy, false): 2, // the cloud behind, the cloud in front
      (WeatherGlyph.cloudy, true): 2,
      (WeatherGlyph.rain, false): 4, // three drops, cloud
      (WeatherGlyph.rain, true): 4,
      (WeatherGlyph.snow, false): 4, // three flakes, cloud
      (WeatherGlyph.snow, true): 4,
    };
    // every paint of a CustomPaint: only a repaint of its own boundary
    // paints it, a layer that is just moved along is not
    final painted = <RenderObject, int>{};
    debugOnProfilePaint = (o) {
      if (o is RenderCustomPaint) painted[o] = (painted[o] ?? 0) + 1;
    };
    try {
      for (final MapEntry(key: (glyph, night), value: n) in count.entries) {
        final why = '$glyph, night: $night';
        painted.clear();
        await t.pumpWidget(icon(glyph, night: night, key: ValueKey((glyph, night))));
        final drawn = layers(t);
        expect(drawn, hasLength(n), reason: why);
        expect([for (final p in drawn) p.parent], everyElement(isA<RenderRepaintBoundary>()), reason: why);
        final start = motion(t);
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(motion(t), isNot(start), reason: '$why: nothing moved');
        expect([for (final p in drawn) painted[p]], everyElement(1), reason: why);
      }
    } finally {
      debugOnProfilePaint = null;
    }
  });

  testWidgets('size is the side of the square, 120 unless given', (t) async {
    await t.pumpWidget(icon(WeatherGlyph.rain));
    expect(t.getSize(find.byType(AnimatedWeatherIcon)), const Size.square(120));
    await t.pumpWidget(icon(WeatherGlyph.rain, size: 72));
    expect(t.getSize(find.byType(AnimatedWeatherIcon)), const Size.square(72));
  });
}
