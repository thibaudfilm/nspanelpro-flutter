import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/palette.dart';
import 'package:nspanel_app/ardoise/scope.dart';
import 'package:nspanel_app/cards/env.dart';
import 'package:nspanel_app/ha/states.dart';

import '../connection_test.dart' show st;
import 'harness.dart';

/// A scope over a widget that writes down the palette it was built with.
Widget Function(PanelEnv env) recorder(void Function(ArdoisePalette) seen) => (env) => ArdoiseScope(
      states: env.states,
      child: Builder(builder: (c) {
        seen(ArdoiseScope.of(c));
        return const SizedBox.expand();
      }),
    );

void main() {
  test('palettes are the spec values', () {
    expect(ArdoisePalette.night.background, const Color(0xFF17212B));
    expect(ArdoisePalette.day.background, const Color(0xFFE8EDF1));
    expect(ArdoisePalette.day.amberText, const Color(0xFF8A5A00));
    expect(ArdoisePalette.night.dot, const Color(0xFF3C4B5A));

    const n = ArdoisePalette.night, d = ArdoisePalette.day;
    expect(
      [n.background, n.surface, n.button, n.text, n.muted, n.amber, n.onAmber, n.amberText, n.dot],
      const [
        Color(0xFF17212B), Color(0xFF233343), Color(0xFF314354), Color(0xFFEEF2F5), Color(0xFFA3B0BD), //
        Color(0xFFF2B24C), Color(0xFF1F1607), Color(0xFFF2B24C), Color(0xFF3C4B5A),
      ],
    );
    expect(
      [d.background, d.surface, d.button, d.text, d.muted, d.amber, d.onAmber, d.amberText, d.dot],
      const [
        Color(0xFFE8EDF1), Color(0xFFFFFFFF), Color(0xFFE3E9EE), Color(0xFF17212B), Color(0xFF55626E), //
        Color(0xFFF2B24C), Color(0xFF1F1607), Color(0xFF8A5A00), Color(0xFFB4BFC9),
      ],
    );
  });

  test('lerp: the ends are the palettes, the middle is neither', () {
    const n = ArdoisePalette.night, d = ArdoisePalette.day;
    expect(ArdoisePalette.lerp(n, d, 0), n);
    expect(ArdoisePalette.lerp(n, d, 1), d);
    final mid = ArdoisePalette.lerp(n, d, .5);
    expect(mid, isNot(n));
    expect(mid, isNot(d));
    expect(mid.background, Color.lerp(n.background, d.background, .5));
    // amber is the same at night and by day, so it does not move
    expect(mid.amber, n.amber);
  });

  test('ardoiseText: Albert Sans, tabular figures', () {
    final s = ardoiseText(size: 124, weight: FontWeight.w200, color: ArdoisePalette.day.text);
    expect(s.fontFamily, 'AlbertSans');
    expect(s.fontSize, 124);
    expect(s.fontWeight, FontWeight.w200);
    expect(s.color, ArdoisePalette.day.text);
    expect(s.fontFeatures, contains(const FontFeature.tabularFigures()));
    expect(ardoiseText(size: 16, color: ArdoisePalette.night.text).fontWeight, FontWeight.w400);
  });

  test('isDay only above the horizon', () {
    HaState sun(String s) => HaState(entityId: 'sun.sun', state: s, attributes: const {});
    expect(isDay(sun('above_horizon')), isTrue);
    expect(isDay(sun('below_horizon')), isFalse);
    expect(isDay(sun('unavailable')), isFalse);
    expect(isDay(null), isFalse);
  });

  testWidgets('no scope: night', (t) async {
    ArdoisePalette? seen;
    await t.pumpWidget(Builder(builder: (c) {
      seen = ArdoiseScope.of(c);
      return const SizedBox();
    }));
    expect(seen, ArdoisePalette.night);
  });

  testWidgets('day above the horizon, night below, a fade between', (t) async {
    ArdoisePalette? seen;
    final (fake, _) = await mountArdoise(
      t,
      {'sun.sun': st('sun.sun', 'above_horizon')},
      recorder((p) => seen = p),
    );
    // the first build is already day: no fade in from night
    expect(seen, ArdoisePalette.day);
    await t.pump(const Duration(seconds: 1));
    expect(seen, ArdoisePalette.day);

    fake.states['sun.sun'] = st('sun.sun', 'below_horizon');
    fake.push('sun.sun');
    await t.pump(); // the state change arrives from the socket
    await t.pump(); // the fade's first frame: a ticker counts from there
    await t.pump(const Duration(milliseconds: 400));
    expect(seen, isNot(ArdoisePalette.day));
    expect(seen, isNot(ArdoisePalette.night));
    await t.pump(const Duration(milliseconds: 500));
    expect(seen, ArdoisePalette.night);

    // and back at sunrise
    fake.states['sun.sun'] = st('sun.sun', 'above_horizon');
    fake.push('sun.sun');
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(seen, isNot(ArdoisePalette.night));
    expect(seen, isNot(ArdoisePalette.day));
    await t.pump(const Duration(milliseconds: 500));
    expect(seen, ArdoisePalette.day);
    expect(t.takeException(), isNull);
  });

  testWidgets('a page nobody sees switches at once, without the fade', (t) async {
    ArdoisePalette? seen;
    final (fake, _) = await mountArdoise(
      t,
      {'sun.sun': st('sun.sun', 'above_horizon')},
      recorder((p) => seen = p),
      active: false,
    );
    expect(seen, ArdoisePalette.day);
    fake.states['sun.sun'] = st('sun.sun', 'below_horizon');
    fake.push('sun.sun');
    await t.pump();
    await t.pump();
    expect(seen, ArdoisePalette.night);
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('no sun.sun: night, no exception', (t) async {
    ArdoisePalette? seen;
    await mountArdoise(
      t,
      {'light.a': st('light.a', 'on')},
      recorder((p) => seen = p),
    );
    await t.pump(const Duration(seconds: 1));
    expect(seen, ArdoisePalette.night);
    expect(t.takeException(), isNull);
  });
}
