import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/chauffage_card.dart';
import 'package:nspanel_app/ardoise/page.dart';
import 'package:nspanel_app/ardoise/palette.dart';
import 'package:nspanel_app/ardoise/registry.dart';
import 'package:nspanel_app/ardoise/scope.dart';
import 'package:nspanel_app/config/dashboard.dart';
import 'package:nspanel_app/ha/states.dart';

import '../connection_test.dart' show FakeHa, st;
import 'harness.dart';

const outside = 'sensor.lens_temperature';
const away = 'input_boolean.appartement_vide';
const salon = 'climate.salon';
const chambre = 'climate.chambre';
const bureau = 'climate.bureau';
const salonT = 'sensor.salon_temperature';
const chambreT = 'sensor.chambre_principale_chambre_sud_temperature';
const bureauT = 'sensor.chambre_amis_chambre_nord_temperature';

/// The dashboard's own card (config/dashboards/ecran-entree.yaml).
const config = <String, dynamic>{
  'type': 'custom:ardoise-chauffage-card',
  'outside': outside,
  'away': away,
  'zones': [
    {'name': 'Séjour', 'climate': salon, 'sensor': salonT},
    {'name': 'Chambre 1', 'climate': chambre, 'sensor': chambreT},
    {'name': 'Chambre 2', 'climate': bureau, 'sensor': bureauT},
  ],
};

/// A Tado zone as HA has it: the state is the hvac mode.
Map<String, dynamic> tado(
  String id, {
  String mode = 'heat',
  num? temperature = 20.0,
  num current = 19.5,
  String action = 'idle',
}) => st(id, mode, {
  'hvac_modes': ['off', 'heat', 'auto'],
  'hvac_action': mode == 'off' ? 'off' : action,
  'current_temperature': current,
  'temperature': ?temperature,
  'min_temp': 5,
  'max_temp': 25,
});

/// A December afternoon: −2,4° outside, the flat lived in, the three zones
/// heating to 20, 19 and 18 and none of them firing. [change] replaces
/// entities, and a null takes one out.
Map<String, Map<String, dynamic>> house([Map<String, Map<String, dynamic>?> change = const {}]) {
  final h = <String, Map<String, dynamic>>{
    'sun.sun': st('sun.sun', 'above_horizon'),
    outside: st(outside, '-2.4', {'unit_of_measurement': '°C'}),
    away: st(away, 'off'),
    salon: tado(salon, temperature: 20.0, current: 19.5),
    chambre: tado(chambre, temperature: 19.0, current: 18.7),
    bureau: tado(bureau, temperature: 18.0, current: 18.4),
    salonT: st(salonT, '19.6', {'unit_of_measurement': '°C'}),
    chambreT: st(chambreT, '18.9', {'unit_of_measurement': '°C'}),
    bureauT: st(bureauT, '19.4', {'unit_of_measurement': '°C'}),
  };
  change.forEach((id, s) => s == null ? h.remove(id) : h[id] = s);
  return h;
}

Future<FakeHa> mount(
  WidgetTester t, {
  Map<String, Map<String, dynamic>>? states,
  CardConfig cfg = config,
  double textScale = 1,
}) async {
  final (fake, _) = await mountArdoise(
    t,
    states ?? house(),
    (env) => ArdoiseScope(
      states: env.states,
      child: ArdoiseFrame(
        child: ChauffageCard(config: cfg, env: env),
      ),
    ),
    textScale: textScale,
  );
  return fake;
}

/// The card as [mount] has it, and a switch that takes it out of the tree -
/// as the pager does with a page two swipes away.
Future<(FakeHa, ValueNotifier<bool>)> mountRemovable(WidgetTester t) async {
  // not disposed: the tree that listens outlives the test body
  final shown = ValueNotifier(true);
  final (fake, _) = await mountArdoise(
    t,
    house(),
    (env) => ValueListenableBuilder<bool>(
      valueListenable: shown,
      builder: (context, on, _) => on
          ? ArdoiseScope(
              states: env.states,
              child: ArdoiseFrame(child: ChauffageCard(config: config, env: env)),
            )
          : const SizedBox.shrink(),
    ),
  );
  return (fake, shown);
}

Finder zone(String climate) => find.byKey(ValueKey('zone-$climate'));
Finder inZone(String climate, String text) => find.descendant(of: zone(climate), matching: find.text(text));
Finder plus(String climate) => find.byKey(Key('plus-$climate'));
Finder minus(String climate) => find.byKey(Key('minus-$climate'));

/// [n] touches of [button], 300 ms apart, the last one just made.
Future<void> burst(WidgetTester t, Finder button, int n) async {
  for (var i = 0; i < n; i++) {
    if (i > 0) await t.pump(const Duration(milliseconds: 300));
    await t.tap(button);
  }
  await t.pump();
}

/// HA's setpoint for [climate] becomes [v], as Tado reports it.
Future<void> report(WidgetTester t, FakeHa fake, String climate, num v) async {
  (fake.states[climate]!['attributes'] as Map)['temperature'] = v;
  await changed(t, fake, climate);
}

/// [id] pushed from HA, and the page drawn again: one pump for the socket,
/// one for the frame.
Future<void> changed(WidgetTester t, FakeHa fake, String id) async {
  fake.push(id);
  await t.pump();
  await t.pump();
}

void main() {
  test('stepSetpoint', () {
    expect(stepSetpoint(20.0, 1), 20.5);
    expect(stepSetpoint(25.0, 1), 25.0);
    expect(stepSetpoint(5.0, -1), 5.0);
  });

  test('stepSetpoint: on the tenth, and never against the touch', () {
    expect(stepSetpoint(20.3, 1), 20.8);
    expect(stepSetpoint(19.0, -1), 18.5);
    expect(stepSetpoint(24.8, 1), 25.0);
    // set past the bounds elsewhere: + does not lower it, − brings it in
    expect(stepSetpoint(26.0, 1), 26.0);
    expect(stepSetpoint(26.0, -1), 25.0);
    expect(stepSetpoint(4.0, -1), 4.0);
  });

  test('insideMean', () {
    HaState s(String v) => HaState(entityId: 'sensor.x', state: v, attributes: const {});
    expect(insideMean([s('19.6'), s('18.9'), s('unavailable')]), 19.3);
    expect(insideMean([s('unavailable')]), isNull);
  });

  test('insideMean: missing sensors left out, the tenth rounded half up', () {
    HaState s(String v) => HaState(entityId: 'sensor.x', state: v, attributes: const {});
    expect(insideMean([s('19.6'), s('18.9'), s('18.4')]), 19.0);
    expect(insideMean([null, s('21.25'), s('unknown')]), 21.3);
    // 18.549999999999997 in floating point
    expect(insideMean([s('18.2'), s('18.9')]), 18.6);
    expect(insideMean(const []), isNull);
    expect(insideMean([null]), isNull);
  });

  testWidgets('three + in a burst: shown at once, one request 2 s after the last', (t) async {
    final fake = await mount(t);
    expect(inZone(salon, '20,0°'), findsOneWidget);
    await burst(t, plus(salon), 3);
    expect(find.text('21,5°'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1900));
    expect(serviceCalls(fake), isEmpty);
    await t.pump(const Duration(milliseconds: 200));
    final call = serviceCalls(fake).single;
    expect('${call['domain']}.${call['service']}', 'climate.set_temperature');
    expect(call['service_data'], {'entity_id': 'climate.salon', 'temperature': 21.5});
  });

  testWidgets('the shown setpoint stays until HA reports it, or 15 s', (t) async {
    final fake = await mount(t);
    await burst(t, plus(salon), 3);
    await t.pump(const Duration(seconds: 2));
    expect(serviceCalls(fake), hasLength(1));
    // HA says something about the zone, but not this setpoint
    await changed(t, fake, salon);
    await t.pump(const Duration(seconds: 14));
    expect(inZone(salon, '21,5°'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(inZone(salon, '20,0°'), findsOneWidget);
    expect(serviceCalls(fake), hasLength(1));
  });

  testWidgets('HA reporting the setpoint ends the hold at once', (t) async {
    final fake = await mount(t);
    await burst(t, plus(salon), 3);
    await t.pump(const Duration(seconds: 2));
    await report(t, fake, salon, 21.5);
    expect(inZone(salon, '21,5°'), findsOneWidget);
    // then the Tado app sets another: shown at once, not 15 s later
    await t.pump(const Duration(seconds: 3));
    await report(t, fake, salon, 19.0);
    expect(inZone(salon, '19,0°'), findsOneWidget);
    expect(serviceCalls(fake), hasLength(1));
  });

  testWidgets('a refused request shows HA’s setpoint again at once', (t) async {
    final fake = await mount(t);
    fake.refuse.add('climate.set_temperature');
    // the connection logs the refusal: kept here, not printed
    final logged = <String?>[];
    final print = debugPrint;
    debugPrint = (m, {wrapWidth}) => logged.add(m);
    try {
      await burst(t, plus(salon), 1);
      expect(inZone(salon, '20,5°'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      expect(serviceCalls(fake), hasLength(1));
      await t.pump();
      expect(inZone(salon, '20,0°'), findsOneWidget);
    } finally {
      debugPrint = print;
    }
    expect(logged, ['call_service climate.set_temperature failed: Bad state: refused']);
  });

  testWidgets('− and + start from what is shown, else from HA', (t) async {
    final fake = await mount(t);
    await burst(t, minus(chambre), 1);
    expect(inZone(chambre, '18,5°'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(serviceCalls(fake).single['service_data'], {'entity_id': chambre, 'temperature': 18.5});
    // the request is out and HA has not answered: the next touch goes on from 18,5
    await burst(t, minus(chambre), 1);
    expect(inZone(chambre, '18,0°'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(serviceCalls(fake).last['service_data'], {'entity_id': chambre, 'temperature': 18.0});
    expect(serviceCalls(fake), hasLength(2));
  });

  testWidgets('back to HA’s setpoint within the 2 s: nothing sent', (t) async {
    final fake = await mount(t);
    await t.tap(plus(salon));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(minus(salon));
    await t.pump();
    expect(inZone(salon, '20,0°'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), isEmpty);
    expect(inZone(salon, '20,0°'), findsOneWidget);
  });

  testWidgets('a zone with no setpoint from HA: –, buttons inert', (t) async {
    final fake = await mount(t, states: house({salon: tado(salon, temperature: null)}));
    expect(inZone(salon, '–'), findsOneWidget);
    await t.tap(plus(salon));
    await t.tap(minus(salon));
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('nothing sent while a finger is down, 2 s after it lifts', (t) async {
    final fake = await mount(t);
    await burst(t, plus(salon), 1);
    // a finger on the page, not on a button: the request waits for it
    final g = await t.startGesture(t.getCenter(find.text('Chauffage')));
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), isEmpty);
    await g.up();
    await t.pump(const Duration(milliseconds: 1900));
    expect(serviceCalls(fake), isEmpty);
    await t.pump(const Duration(milliseconds: 200));
    expect(serviceCalls(fake).single['service_data'], {'entity_id': salon, 'temperature': 20.5});
  });

  testWidgets('a reversal while the first request is in flight is still sent', (t) async {
    final fake = await mount(t);
    await burst(t, plus(salon), 2);
    await t.pump(const Duration(seconds: 2));
    expect(serviceCalls(fake).single['service_data'], {'entity_id': salon, 'temperature': 21.0});
    // Tado has not confirmed - HA still says 20 - and the tenant goes back to 20
    await burst(t, minus(salon), 2);
    expect(inZone(salon, '20,0°'), findsOneWidget);
    // HA says something else about the zone meanwhile, not its setpoint
    (fake.states[salon]!['attributes'] as Map)['current_temperature'] = 19.7;
    await changed(t, fake, salon);
    expect(inZone(salon, '20,0°'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(serviceCalls(fake), hasLength(2));
    expect(serviceCalls(fake).last['service_data'], {'entity_id': salon, 'temperature': 20.0});
    // the first request lands, then the second: 21 is never shown
    await report(t, fake, salon, 21.0);
    expect(inZone(salon, '20,0°'), findsOneWidget);
    await report(t, fake, salon, 20.0);
    expect(inZone(salon, '20,0°'), findsOneWidget);
    await t.pump(const Duration(seconds: 16));
    expect(inZone(salon, '20,0°'), findsOneWidget);
    expect(serviceCalls(fake), hasLength(2));
  });

  testWidgets('a burst still waiting when the card goes is sent as it goes', (t) async {
    final (fake, shown) = await mountRemovable(t);
    await burst(t, plus(salon), 3);
    await t.pump(const Duration(milliseconds: 500));
    expect(serviceCalls(fake), isEmpty);
    shown.value = false;
    await t.pump();
    expect(find.byType(ChauffageCard), findsNothing);
    expect(serviceCalls(fake).single['service_data'], {'entity_id': salon, 'temperature': 21.5});
    // its 2 s went with it: no second request, no timer left
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), hasLength(1));
  });

  testWidgets('leaving with a reversal waiting on a request in flight sends it', (t) async {
    final (fake, shown) = await mountRemovable(t);
    await burst(t, plus(salon), 2);
    await t.pump(const Duration(seconds: 2));
    expect(serviceCalls(fake), hasLength(1));
    await burst(t, minus(salon), 2);
    shown.value = false;
    await t.pump();
    expect(serviceCalls(fake), hasLength(2));
    expect(serviceCalls(fake).last['service_data'], {'entity_id': salon, 'temperature': 20.0});
    await t.pump(const Duration(seconds: 16));
    expect(serviceCalls(fake), hasLength(2));
  });

  testWidgets('leaving with nothing new for HA, or the flat emptied: nothing sent', (t) async {
    final (fake, shown) = await mountRemovable(t);
    // back to HA's 20 within the 2 s
    await t.tap(plus(salon));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(minus(salon));
    // and a burst the away automation overtakes
    await burst(t, plus(chambre), 1);
    fake.states[away]!['state'] = 'on';
    await changed(t, fake, away);
    shown.value = false;
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), isEmpty);
  });

  testWidgets('zone off: « Arrêt », buttons inert, never a call', (t) async {
    final fake = await mount(t, states: house({salon: tado(salon, mode: 'off')}));
    expect(inZone(salon, 'Arrêt'), findsOneWidget);
    expect(inZone(salon, '20,0°'), findsNothing);
    await t.tap(plus(salon));
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), isEmpty);
    expect(inZone(salon, 'Arrêt'), findsOneWidget);
  });

  testWidgets('away: buttons inert, « Mode absent »', (t) async {
    final fake = await mount(t, states: house({away: st(away, 'on'), salon: tado(salon, temperature: 16.0)}));
    expect(find.text('Mode absent'), findsOneWidget);
    await t.tap(plus(salon));
    await t.tap(minus(chambre));
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), isEmpty);
    expect(inZone(salon, '16,0°'), findsOneWidget);
    expect(inZone(chambre, '19,0°'), findsOneWidget);
  });

  testWidgets('away coming on mid-burst: the burst is dropped, never sent', (t) async {
    final fake = await mount(t);
    expect(find.text('Mode absent'), findsNothing);
    await burst(t, plus(salon), 2);
    expect(inZone(salon, '21,0°'), findsOneWidget);
    fake.states[away]!['state'] = 'on';
    await changed(t, fake, away);
    expect(find.text('Mode absent'), findsOneWidget);
    expect(inZone(salon, '20,0°'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), isEmpty);
  });

  testWidgets('flame only while heating', (t) async {
    final fake = await mount(t, states: house({salon: tado(salon, action: 'heating')}));
    expect(find.byKey(const Key('flame-climate.salon')), findsOneWidget);
    expect(find.byKey(const Key('flame-climate.chambre')), findsNothing);
    (fake.states[salon]!['attributes'] as Map)['hvac_action'] = 'idle';
    await changed(t, fake, salon);
    expect(find.byKey(const Key('flame-climate.salon')), findsNothing);
  });

  testWidgets('Dehors and Dedans', (t) async {
    await mount(t);
    expect(find.text('Chauffage'), findsOneWidget);
    expect(find.text('Dehors'), findsOneWidget);
    expect(find.text('Dedans'), findsOneWidget);
    expect(find.text('−2°'), findsOneWidget);
    expect(find.text('19,3°'), findsOneWidget);
    expect(inZone(salon, 'Actuel 19,6°'), findsOneWidget);
    expect(inZone(chambre, 'Actuel 18,9°'), findsOneWidget);
    expect(inZone(bureau, 'Actuel 19,4°'), findsOneWidget);
  });

  testWidgets('a sensor gone: the thermostat’s own reading, Dedans from the others', (t) async {
    await mount(t, states: house({bureauT: st(bureauT, 'unavailable')}));
    expect(inZone(bureau, 'Actuel 18,4°'), findsOneWidget);
    // (19,6 + 18,9) / 2
    expect(find.text('19,3°'), findsOneWidget);
  });

  testWidgets('no sensor and no outside reading: Indisponible, no gray box', (t) async {
    await mount(t, states: house({outside: null, salonT: null, chambreT: null, bureauT: null}));
    expect(find.text('Indisponible'), findsNWidgets(2));
    // the thermostats still say how warm it is
    expect(inZone(salon, 'Actuel 19,5°'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('missing entity: Indisponible, no gray box', (t) async {
    final fake = await mount(t, states: house({bureau: null}));
    expect(inZone(bureau, 'Indisponible'), findsOneWidget);
    expect(find.text('Chambre 2'), findsOneWidget);
    await t.tap(plus(bureau));
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), isEmpty);
    // the other zones still work
    await burst(t, plus(salon), 1);
    await t.pump(const Duration(seconds: 2));
    expect(serviceCalls(fake), hasLength(1));
    expect(t.takeException(), isNull);
  });

  testWidgets('an unavailable thermostat: Indisponible, its buttons inert', (t) async {
    final fake = await mount(t, states: house({chambre: tado(chambre, mode: 'unavailable', temperature: 19.0)}));
    expect(inZone(chambre, 'Indisponible'), findsOneWidget);
    // its last setpoint is not HA's word any more
    expect(inZone(chambre, '19,0°'), findsNothing);
    expect(inZone(chambre, '–'), findsOneWidget);
    await t.tap(minus(chambre));
    await t.pump(const Duration(seconds: 3));
    expect(serviceCalls(fake), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('a card with nothing in it is no gray box', (t) async {
    await mount(t, cfg: const {'type': 'custom:ardoise-chauffage-card'});
    expect(find.text('Chauffage'), findsOneWidget);
    expect(find.text('Indisponible'), findsNWidgets(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('laid out as the mockup, whatever the text size', (t) async {
    for (final scale in [1.0, 1.4]) {
      await mount(t, textScale: scale, states: house({away: st(away, 'on')}));
      expect(t.getTopLeft(find.text('Chauffage')), const Offset(24, 24));
      expect(t.getTopLeft(find.text('Dehors')), const Offset(24, 64));
      expect(t.getTopLeft(find.text('Dedans')), const Offset(246, 64));
      expect(t.getRect(find.text('Dehors')).height, 19);
      expect(t.getTopLeft(find.text('−2°')).dy, 87);
      expect(t.getRect(find.text('−2°')).height, 38);
      final ids = [salon, chambre, bureau];
      for (var i = 0; i < ids.length; i++) {
        final top = 143 + 96.0 * i;
        expect(t.getRect(zone(ids[i])), Rect.fromLTWH(24, top, 432, 86), reason: ids[i]);
        expect(t.getRect(minus(ids[i])), Rect.fromLTWH(248, top + 17, 52, 52), reason: ids[i]);
        expect(t.getRect(plus(ids[i])), Rect.fromLTWH(390, top + 17, 52, 52), reason: ids[i]);
      }
      expect(t.getTopLeft(find.text('Séjour')).dx, 42);
      // the last zone ends above the dots' strip
      expect(t.getRect(zone(bureau)).bottom, lessThanOrEqualTo(480 - ArdoiseFrame.safeStrip));
      // « Mode absent » on the title's line, at its end
      expect(t.getRect(find.text('Mode absent')).right, 456);
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('colours: the zone a surface, the flame amber, the night palette after dark', (t) async {
    await mount(t, states: house({salon: tado(salon, action: 'heating'), 'sun.sun': st('sun.sun', 'below_horizon')}));
    final box = t.widget<DecoratedBox>(zone(salon)).decoration as BoxDecoration;
    expect(box.color, ArdoisePalette.night.surface);
    final flame = t.widget<CustomPaint>(
      find.descendant(of: find.byKey(const Key('flame-climate.salon')), matching: find.byType(CustomPaint)),
    );
    expect((flame.painter! as dynamic).color, ArdoisePalette.night.amberText);
  });

  testWidgets('custom:ardoise-chauffage-card is this card in its frame', (t) async {
    await mountArdoise(t, house(), (env) => buildArdoiseCard({...config}, env)!);
    expect(find.descendant(of: find.byType(ArdoiseFrame), matching: find.byType(ChauffageCard)), findsOneWidget);
    expect(find.byType(ArdoiseScope), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
