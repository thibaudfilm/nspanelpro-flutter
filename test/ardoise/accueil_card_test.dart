import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/accueil_card.dart';
import 'package:nspanel_app/ardoise/page.dart';
import 'package:nspanel_app/ardoise/palette.dart';
import 'package:nspanel_app/ardoise/registry.dart';
import 'package:nspanel_app/ardoise/scope.dart';
import 'package:nspanel_app/ardoise/weather_icons.dart';
import 'package:nspanel_app/l10n/strings.dart';

import '../connection_test.dart' show FakeHa, st;
import 'harness.dart';

final f = [
  {'datetime': '2026-12-15T00:00:00+01:00', 'condition': 'partlycloudy', 'temperature': 4, 'templow': -6},
  {'datetime': '2026-12-16T00:00:00+01:00', 'condition': 'snowy', 'temperature': 1, 'templow': -9},
];

/// What MeteoSwiss sends for the same two days: the date alone.
final meteoSwiss = [
  {'datetime': '2026-12-15', 'condition': 'partlycloudy', 'temperature': 4, 'templow': -6},
  {'datetime': '2026-12-16', 'condition': 'snowy', 'temperature': 1, 'templow': -9},
];

const weather = 'weather.meteosuisse_lens';
const outside = 'sensor.sensor_exterior_temperature';
const lights = 'light.toutes_les_lumieres';
const away = 'input_boolean.appartement_vide';

const config = <String, dynamic>{
  'type': 'custom:ardoise-accueil-card',
  'weather': weather,
  'temperature': outside,
  'lights': lights,
  'away': away,
  'script': 'script.luminosite_generale',
};

Map<String, Map<String, dynamic>> house({
  String sun = 'above_horizon',
  String condition = 'partlycloudy',
  String? temperature = '-2.4',
  String light = 'on',
  String? vide = 'off',
}) => {
  'sun.sun': st('sun.sun', sun),
  weather: st(weather, condition),
  if (temperature != null) outside: st(outside, temperature, {'unit_of_measurement': '°C'}),
  lights: st(lights, light),
  if (vide != null) away: st(away, vide),
};

/// The card in its page, as the registry frames it, at [now] (8:12 on
/// Tuesday 15 December unless given).
Future<FakeHa> mount(
  WidgetTester t, {
  Map<String, Map<String, dynamic>>? states,
  DateTime Function()? now,
  Map<String, dynamic> extra = const {},
  bool active = true,
  double textScale = 1,
  List<Map<String, dynamic>>? forecast,
}) async {
  final (fake, _) = await mountArdoise(
    t,
    states ?? house(),
    (env) => ArdoiseScope(
      states: env.states,
      child: ArdoiseFrame(
        child: AccueilCard(
          config: {...config, ...extra},
          env: env,
          now: now ?? () => DateTime(2026, 12, 15, 8, 12),
        ),
      ),
    ),
    active: active,
    textScale: textScale,
    forecast: forecast ?? f,
  );
  return fake;
}

AnimatedWeatherIcon icon(WidgetTester t) => t.widget<AnimatedWeatherIcon>(find.byType(AnimatedWeatherIcon));

Color? fill(WidgetTester t, String key) =>
    (t.widget<DecoratedBox>(find.byKey(ValueKey(key))).decoration as BoxDecoration).color;

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

void main() {
  test('summary: high by day, the coming night by night', () {
    expect(weatherSummary(Strings.fr, condition: 'partlycloudy', forecast: f, day: true, now: DateTime(2026, 12, 15, 10)), 'Éclaircies, jusqu’à 4°');
    expect(weatherSummary(Strings.fr, condition: 'partlycloudy', forecast: f, day: false, now: DateTime(2026, 12, 15, 20)), 'Éclaircies, −9° cette nuit');
    expect(weatherSummary(Strings.fr, condition: 'snowy', forecast: f.sublist(1), day: false, now: DateTime(2026, 12, 16, 3)), 'Neige, −9° cette nuit');
    expect(weatherSummary(Strings.fr, condition: 'partlycloudy', forecast: const [], day: true, now: DateTime(2026, 12, 15, 10)), 'Éclaircies');
  });

  test('MeteoSwiss: a date alone is the same day as midnight with its zone', () {
    // the calendar date as written, whatever the zone the test runs in (CI
    // is UTC, where 2026-12-15T00:00+01:00 is still the 14th)
    for (final list in [f, meteoSwiss]) {
      final reason = list.first['datetime'] as String;
      expect(dayHigh(list, DateTime(2026, 12, 15, 0, 5)), 4, reason: reason);
      expect(dayHigh(list, DateTime(2026, 12, 15, 10)), 4, reason: reason);
      expect(dayHigh(list, DateTime(2026, 12, 16, 23, 59)), 1, reason: reason);
      expect(dayHigh(list, DateTime(2026, 12, 17, 10)), isNull, reason: reason);
      expect(nightLow(list, DateTime(2026, 12, 15, 11, 59)), -6, reason: reason);
      expect(nightLow(list, DateTime(2026, 12, 15, 20)), -9, reason: reason);
      expect(nightLow(list, DateTime(2026, 12, 16, 3)), -9, reason: reason);
      expect(nightLow(list, DateTime(2026, 12, 16, 12)), isNull, reason: reason);
      expect(weatherSummary(Strings.fr, condition: 'partlycloudy', forecast: list, day: true, now: DateTime(2026, 12, 15, 10)), 'Éclaircies, jusqu’à 4°');
      expect(weatherSummary(Strings.fr, condition: 'partlycloudy', forecast: list, day: false, now: DateTime(2026, 12, 15, 20)), 'Éclaircies, −9° cette nuit');
      expect(weatherSummary(Strings.fr, condition: 'snowy', forecast: list.sublist(1), day: false, now: DateTime(2026, 12, 16, 3)), 'Neige, −9° cette nuit');
    }
  });

  test('a slot without a number or a date is no answer', () {
    final odd = [
      {'datetime': '2026-12-15', 'condition': 'sunny'},
      {'condition': 'sunny', 'temperature': 9, 'templow': 1},
      'nonsense',
    ];
    expect(dayHigh(odd, DateTime(2026, 12, 15, 10)), isNull);
    expect(nightLow(odd, DateTime(2026, 12, 15, 10)), isNull);
    expect(weatherSummary(Strings.fr, condition: 'sunny', forecast: odd, day: true, now: DateTime(2026, 12, 15, 10)), 'Ensoleillé');
  });

  testWidgets('time, date, outside temperature, icon', (t) async {
    await mount(t);
    expect(find.text('08:12'), findsOneWidget);
    expect(find.text('Mardi 15 décembre'), findsOneWidget);
    expect(find.text('−2°'), findsOneWidget);
    expect(find.byType(AnimatedWeatherIcon), findsOneWidget);
    expect(icon(t).glyph, WeatherGlyph.partlyCloudy);
    expect(icon(t).night, isFalse);
    expect(icon(t).animate, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('the summary on the card, from the forecast subscription', (t) async {
    // the feed keeps the slots that are not over yet by the real clock, so
    // this one is today's and tomorrow's
    final today = DateTime.now();
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    await mount(t, now: DateTime.now, forecast: [
      {'datetime': _day(today), 'condition': 'partlycloudy', 'temperature': 4, 'templow': -6},
      {'datetime': _day(tomorrow), 'condition': 'snowy', 'temperature': 1, 'templow': -9},
    ]);
    await t.pump();
    expect(find.text('Éclaircies, jusqu’à 4°'), findsOneWidget);
  });

  testWidgets('midnight passes without a touch', (t) async {
    var clock = DateTime(2026, 12, 15, 23, 59, 30);
    await mount(t, now: () => clock);
    expect(find.text('23:59'), findsOneWidget);
    expect(find.text('Mardi 15 décembre'), findsOneWidget);
    clock = DateTime(2026, 12, 16, 0, 0, 1);
    await t.pump(const Duration(seconds: 31));
    expect(find.text('Mercredi 16 décembre'), findsOneWidget);
    expect(find.text('00:00'), findsOneWidget);
    // and on, a minute at a time
    clock = DateTime(2026, 12, 16, 0, 1, 0);
    await t.pump(const Duration(seconds: 59));
    expect(find.text('00:01'), findsOneWidget);
  });

  testWidgets('the clock getting narrower moves nothing else', (t) async {
    var clock = DateTime(2026, 12, 15, 11, 11);
    await mount(t, now: () => clock);
    Map<String, Rect> where() => {
      for (final s in ['Mardi 15 décembre', '−2°', 'Bonne nuit', 'Je pars']) s: t.getRect(find.text(s)),
      'icon': t.getRect(find.byType(AnimatedWeatherIcon)),
    };
    final before = where();
    final clockLeft = t.getTopLeft(find.text('11:11'));
    clock = DateTime(2026, 12, 15, 10, 0);
    await t.pump(const Duration(seconds: 61));
    expect(find.text('10:00'), findsOneWidget);
    expect(where(), before);
    expect(t.getTopLeft(find.text('10:00')), clockLeft);
  });

  testWidgets('laid out as the mockup: 30 px in, the buttons end 40 px up', (t) async {
    await mount(t);
    expect(t.getRect(find.byKey(const ValueKey('accueil-goodnight'))), const Rect.fromLTWH(30, 340, 204, 100));
    expect(t.getRect(find.byKey(const ValueKey('accueil-away'))), const Rect.fromLTWH(246, 340, 204, 100));
    expect(t.getRect(find.byType(AnimatedWeatherIcon)).topLeft.dx, 30);
    expect(t.getSize(find.byType(AnimatedWeatherIcon)), const Size.square(88));
    expect(t.getTopLeft(find.text('Mardi 15 décembre')), const Offset(30, 30));
    expect(t.getTopLeft(find.text('08:12')).dx, 30);
    // the frame keeps the panel's text size out of it
    await mount(t, textScale: 1.4);
    expect(t.getRect(find.byKey(const ValueKey('accueil-goodnight'))), const Rect.fromLTWH(30, 340, 204, 100));
    expect(t.takeException(), isNull);
  });

  testWidgets('Bonne nuit: lights on → script.turn_on niveau 77, feedback 2.5 s', (t) async {
    final fake = await mount(t);
    await t.tap(find.text('Bonne nuit'));
    await t.pump();
    expect(serviceCalls(fake).single, containsPair('service_data', {'entity_id': 'script.luminosite_generale', 'variables': {'niveau': 77}}));
    expect(serviceCalls(fake).single, containsPair('domain', 'script'));
    expect(serviceCalls(fake).single, containsPair('service', 'turn_on'));
    expect(find.text('Lumières à 30\u00a0%'), findsOneWidget);
    expect(find.byKey(const ValueKey('accueil-icon-check')), findsOneWidget);
    await t.pump(const Duration(milliseconds: 2400));
    expect(find.text('Lumières à 30\u00a0%'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('Bonne nuit'), findsOneWidget);
    expect(find.byKey(const ValueKey('accueil-icon-moon')), findsOneWidget);
    expect(serviceCalls(fake), hasLength(1));
  });

  testWidgets('a command goes when the finger lifts, not while it is down', (t) async {
    final fake = await mount(t);
    final g = await t.startGesture(t.getCenter(find.text('Bonne nuit')));
    await t.pump(const Duration(milliseconds: 300));
    expect(serviceCalls(fake), isEmpty);
    await g.up();
    await t.pump();
    expect(serviceCalls(fake), hasLength(1));
  });

  testWidgets('Bonne nuit: nothing on → no call, « Rien d’allumé »', (t) async {
    final fake = await mount(t, states: house(light: 'off'));
    await t.tap(find.text('Bonne nuit'));
    await t.pump();
    expect(serviceCalls(fake), isEmpty);
    expect(find.text('Rien d’allumé'), findsOneWidget);
    expect(find.byKey(const ValueKey('accueil-icon-check')), findsNothing);
    await t.pump(const Duration(milliseconds: 2600));
    expect(find.text('Bonne nuit'), findsOneWidget);
    expect(serviceCalls(fake), isEmpty);
  });

  testWidgets('Bonne nuit refused: back to « Bonne nuit » at once, no check left', (t) async {
    final fake = await mount(t);
    fake.refuse.add('script.turn_on');
    // the connection logs the refusal: kept here, not printed
    final logged = <String?>[];
    final print = debugPrint;
    debugPrint = (m, {wrapWidth}) => logged.add(m);
    try {
      await t.tap(find.text('Bonne nuit'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(serviceCalls(fake), hasLength(1));
      expect(find.text('Lumières à 30\u00a0%'), findsNothing);
      expect(find.byKey(const ValueKey('accueil-icon-check')), findsNothing);
      expect(find.text('Bonne nuit'), findsOneWidget);
      expect(find.byKey(const ValueKey('accueil-icon-moon')), findsOneWidget);
    } finally {
      debugPrint = print;
    }
    expect(logged, ['call_service script.turn_on failed: Bad state: refused']);
  });

  testWidgets('Je pars needs a second touch within 4 s', (t) async {
    final fake = await mount(t);
    await t.tap(find.text('Je pars'));
    await t.pump();
    expect(find.text('Touchez encore pour partir'), findsOneWidget);
    expect(serviceCalls(fake), isEmpty);
    await t.pump(const Duration(milliseconds: 4100));
    expect(find.text('Je pars'), findsOneWidget);
    expect(serviceCalls(fake), isEmpty);

    await t.tap(find.text('Je pars'));
    await t.pump();
    await t.tap(find.text('Touchez encore pour partir'));
    await t.pump();
    final call = serviceCalls(fake).single;
    expect('${call['domain']}.${call['service']}', 'input_boolean.turn_on');
    expect(call['service_data'], {'entity_id': 'input_boolean.appartement_vide'});
    // HA says the flat is empty a beat later
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Je rentre'), findsOneWidget);
    expect(find.text('Mode absent'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('away: amber Je rentre in one touch, « Mode absent » above the time', (t) async {
    final fake = await mount(t, states: house(vide: 'on'));
    expect(find.text('Mode absent'), findsOneWidget);
    expect(find.text('Je rentre'), findsOneWidget);
    expect(t.getRect(find.text('Mode absent')).bottom, lessThanOrEqualTo(t.getRect(find.text('08:12')).top));
    expect(fill(t, 'accueil-away'), ArdoisePalette.day.amber);
    expect(fill(t, 'accueil-goodnight'), ArdoisePalette.day.surface);
    await t.tap(find.text('Je rentre'));
    await t.pump();
    final call = serviceCalls(fake).single;
    expect('${call['domain']}.${call['service']}', 'input_boolean.turn_off');
    expect(call['service_data'], {'entity_id': 'input_boolean.appartement_vide'});
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Je pars'), findsOneWidget);
    expect(find.text('Mode absent'), findsNothing);
    expect(fill(t, 'accueil-away'), ArdoisePalette.day.surface);
  });

  testWidgets('the flat emptied elsewhere inside the 4 s: no « Je pars » half-done left', (t) async {
    final fake = await mount(t);
    await t.tap(find.text('Je pars'));
    await t.pump();
    expect(find.text('Touchez encore pour partir'), findsOneWidget);
    // set empty from a phone before the second touch
    fake.states[away]!['state'] = 'on';
    fake.push(away);
    await t.pump();
    await t.pump();
    expect(find.text('Je rentre'), findsOneWidget);
    await t.tap(find.text('Je rentre'));
    await t.pump();
    // HA says the flat is lived in again a beat later, well inside the 4 s
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Je pars'), findsOneWidget);
    expect(find.text('Touchez encore pour partir'), findsNothing);
    final call = serviceCalls(fake).single;
    expect('${call['domain']}.${call['service']}', 'input_boolean.turn_off');
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('MeteoSwiss unavailable: no icon, no summary, temperature stays', (t) async {
    await mount(t, states: house(condition: 'unavailable'));
    expect(find.byType(AnimatedWeatherIcon), findsNothing);
    expect(find.textContaining('Éclaircies'), findsNothing);
    expect(find.textContaining('Indisponible'), findsNothing);
    expect(find.text('−2°'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('missing entity: Indisponible, no gray box', (t) async {
    await mount(t, states: house(temperature: null));
    expect(find.text('Indisponible'), findsOneWidget);
    expect(find.text('–'), findsNothing);
    expect(find.byType(AnimatedWeatherIcon), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a temperature that is not a number is Indisponible too', (t) async {
    await mount(t, states: house(temperature: 'unknown'));
    expect(find.text('Indisponible'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('no away entity: Indisponible, and the button does nothing', (t) async {
    final fake = await mount(t, states: house(vide: null));
    expect(find.text('Indisponible'), findsOneWidget);
    expect(find.text('Je pars'), findsNothing);
    await t.tap(find.text('Indisponible'));
    await t.pump();
    expect(find.text('Touchez encore pour partir'), findsNothing);
    expect(serviceCalls(fake), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('no light group, or one HA cannot read: Bonne nuit is Indisponible and does nothing', (t) async {
    final cases = {
      'missing': house()..remove(lights),
      'unavailable': house(light: 'unavailable'),
      'unknown': house(light: 'unknown'),
    };
    for (final MapEntry(key: why, value: states) in cases.entries) {
      final fake = await mount(t, states: states);
      expect(find.text('Bonne nuit'), findsNothing, reason: why);
      expect(find.descendant(of: find.byKey(const ValueKey('accueil-goodnight')), matching: find.text('Indisponible')),
          findsOneWidget, reason: why);
      expect(t.widget<Text>(find.text('Indisponible')).style?.color, ArdoisePalette.day.muted, reason: why);
      await t.tap(find.text('Indisponible'));
      await t.pump();
      expect(find.text('Rien d’allumé'), findsNothing, reason: why);
      expect(find.text('Lumières à 30\u00a0%'), findsNothing, reason: why);
      expect(serviceCalls(fake), isEmpty, reason: why);
      expect(t.takeException(), isNull, reason: why);
    }
  });

  testWidgets('at night: the moon icon and the night palette', (t) async {
    await mount(t, states: house(sun: 'below_horizon', condition: 'clear-night'), now: () => DateTime(2026, 12, 15, 21, 47));
    expect(icon(t).night, isTrue);
    expect(icon(t).glyph, WeatherGlyph.clear);
    expect(find.text('21:47'), findsOneWidget);
    expect(fill(t, 'accueil-goodnight'), ArdoisePalette.night.surface);
  });

  testWidgets('icon still off screen', (t) async {
    await mount(t, active: false);
    expect(icon(t).animate, isFalse);
  });

  testWidgets('animate: touch → 10 s after a touch, then still', (t) async {
    await mount(t, extra: {'animate': 'touch'});
    expect(icon(t).animate, isFalse);
    final g = await t.startGesture(t.getCenter(find.byType(AccueilCard)));
    await t.pump();
    expect(icon(t).animate, isTrue);
    await g.up();
    await t.pump(const Duration(milliseconds: 10100));
    expect(icon(t).animate, isFalse);
  });

  testWidgets('animate: touch → 10 s when the condition changes too', (t) async {
    final fake = await mount(t, extra: {'animate': 'touch'});
    expect(icon(t).animate, isFalse);
    fake.states[weather]!['state'] = 'snowy';
    fake.push(weather);
    await t.pump();
    await t.pump();
    expect(icon(t).glyph, WeatherGlyph.snow);
    expect(icon(t).animate, isTrue);
    await t.pump(const Duration(milliseconds: 10100));
    expect(icon(t).animate, isFalse);
  });

  testWidgets('animate: touch, off screen: still even after a touch', (t) async {
    await mount(t, extra: {'animate': 'touch'}, active: false);
    final g = await t.startGesture(t.getCenter(find.byType(AccueilCard)));
    await t.pump();
    expect(icon(t).animate, isFalse);
    await g.up();
    await t.pump(const Duration(milliseconds: 10100));
  });

  testWidgets('custom:ardoise-accueil-card is this card in its frame', (t) async {
    await mountArdoise(t, house(), (env) => buildArdoiseCard({...config}, env)!, forecast: f);
    expect(find.descendant(of: find.byType(ArdoiseFrame), matching: find.byType(AccueilCard)), findsOneWidget);
    expect(find.byType(ArdoiseScope), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
