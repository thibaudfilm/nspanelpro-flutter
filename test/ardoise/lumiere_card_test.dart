import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/lumiere_card.dart';
import 'package:nspanel_app/ardoise/page.dart';
import 'package:nspanel_app/ardoise/palette.dart';
import 'package:nspanel_app/ardoise/registry.dart';
import 'package:nspanel_app/ardoise/scope.dart';
import 'package:nspanel_app/config/dashboard.dart';
import 'package:nspanel_app/ha/states.dart';

import '../connection_test.dart' show FakeHa, st;
import 'harness.dart';

const general = 'light.toutes_les_lumieres';
const script = 'script.luminosite_generale';

/// The dashboard's own card (config/dashboards/ecran-entree.yaml).
const config = <String, dynamic>{
  'type': 'custom:ardoise-lumiere-card',
  'general': general,
  'script': script,
  'rooms': [
    {
      'name': 'Séjour',
      'entities': ['light.bar', 'light.living_up', 'light.living_mid', 'light.living_down', 'light.floor_lamp_kitchen'],
    },
    {
      'name': 'Chambre 1',
      'entities': ['light.master_bedroom', 'light.bed'],
    },
    {
      'name': 'Chambre 2',
      'entities': ['light.office'],
    },
    {
      'name': 'Salle de bain',
      'entities': ['light.toilet', 'light.shower', 'switch.bathroom_mirror'],
    },
  ],
};

/// An evening: everything at 65 %, the living room at 70 % (the bar full,
/// the middle bulb at 40 %), the bathroom at 60 % with its mirror, both
/// bedrooms off. [change] replaces entities, and a null takes one out.
Map<String, Map<String, dynamic>> house([Map<String, Map<String, dynamic>?> change = const {}]) {
  final h = <String, Map<String, dynamic>>{
    'sun.sun': st('sun.sun', 'above_horizon'),
    general: st(general, 'on', {'brightness': 166}),
    'light.bar': st('light.bar', 'on', {'brightness': 255}),
    'light.living_up': st('light.living_up', 'off'),
    'light.living_mid': st('light.living_mid', 'on', {'brightness': 102}),
    'light.living_down': st('light.living_down', 'off'),
    'light.floor_lamp_kitchen': st('light.floor_lamp_kitchen', 'off'),
    'light.master_bedroom': st('light.master_bedroom', 'off'),
    'light.bed': st('light.bed', 'off'),
    'light.office': st('light.office', 'off'),
    'light.toilet': st('light.toilet', 'on', {'brightness': 255}),
    'light.shower': st('light.shower', 'on', {'brightness': 51}),
    'switch.bathroom_mirror': st('switch.bathroom_mirror', 'on'),
  };
  change.forEach((id, s) => s == null ? h.remove(id) : h[id] = s);
  return h;
}

/// Every lamp off.
Map<String, Map<String, dynamic>> dark() => house({
  general: st(general, 'off'),
  'light.bar': st('light.bar', 'off'),
  'light.living_mid': st('light.living_mid', 'off'),
  'light.toilet': st('light.toilet', 'off'),
  'light.shower': st('light.shower', 'off'),
  'switch.bathroom_mirror': st('switch.bathroom_mirror', 'off'),
});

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
      child: ArdoiseFrame(child: LumiereCard(config: cfg, env: env)),
    ),
    textScale: textScale,
  );
  return fake;
}

const slider = Key('ardoise-slider');
const fillKey = ValueKey('ardoise-slider-fill');

Finder tile(String name) => find.byKey(ValueKey('ardoise-room-$name'));
Finder inTile(String name, String text) => find.descendant(of: tile(name), matching: find.text(text));
Color? fill(WidgetTester t, String name) => (t.widget<DecoratedBox>(tile(name)).decoration as BoxDecoration).color;

/// p in the header's « Général p % ».
int level(WidgetTester t) {
  final header = RegExp('^Général (\\d+)\u00a0%\$');
  final m = [
    for (final w in t.widgetList<Text>(find.byType(Text))) header.firstMatch(w.data ?? w.textSpan?.toPlainText() ?? ''),
  ].nonNulls.single;
  return int.parse(m.group(1)!);
}

/// A drag on the slider, the finger lifted at the end.
Future<void> drag(WidgetTester t, double dy) async {
  final g = await t.startGesture(t.getCenter(find.byKey(slider)));
  await g.moveBy(Offset(0, dy));
  await t.pump();
  await g.up();
  await t.pump();
}

void main() {
  test('roomState', () {
    HaState l(String id, String s, [int? b]) => HaState(entityId: id, state: s, attributes: {if (b != null) 'brightness': b});
    expect(roomState([l('light.toilet', 'on', 255), l('light.shower', 'on', 51), l('switch.bathroom_mirror', 'on')]).percent, 60);
    expect(roomState([l('light.office', 'off')]).on, isFalse);
    expect(roomState([l('switch.bathroom_mirror', 'on')]).percent, isNull);
    expect(roomState([null, l('light.bed', 'unavailable')]).broken, isTrue);
    expect(roomState([null, l('light.bed', 'on', 128)]).broken, isFalse);
  });

  test('roomState: an off lamp keeps its brightness out of the mean', () {
    HaState l(String id, String s, [int? b]) => HaState(entityId: id, state: s, attributes: {'brightness': ?b});
    final s = roomState([l('light.bar', 'on', 255), l('light.living_up', 'off', 3), l('light.living_mid', 'on', 102)]);
    expect(s.on, isTrue);
    expect(s.percent, 70);
    expect(s.broken, isFalse);
    expect(roomState([l('light.office', 'unknown')]), const RoomState(on: false, percent: null, broken: true));
    expect(roomState(const []).broken, isTrue);
  });

  testWidgets('tiles: 70 % / Éteint / Allumé / Indisponible', (t) async {
    await mount(
      t,
      states: house({
        'light.office': st('light.office', 'unavailable'),
        'light.toilet': st('light.toilet', 'off'),
        'light.shower': st('light.shower', 'off'),
      }),
    );
    expect(find.text('Lumière'), findsOneWidget);
    expect(level(t), 65);
    expect(inTile('Séjour', '70\u00a0%'), findsOneWidget);
    expect(inTile('Chambre 1', 'Éteint'), findsOneWidget);
    expect(inTile('Chambre 2', 'Indisponible'), findsOneWidget);
    // the mirror alone: on, with no brightness to show
    expect(inTile('Salle de bain', 'Allumé'), findsOneWidget);
    expect(fill(t, 'Séjour'), ArdoisePalette.day.amber);
    expect(fill(t, 'Chambre 1'), ArdoisePalette.day.surface);
    expect(fill(t, 'Chambre 2'), ArdoisePalette.day.surface);
    expect(fill(t, 'Salle de bain'), ArdoisePalette.day.amber);
    expect(t.takeException(), isNull);
  });

  testWidgets('a lit room turns all its entities off', (t) async {
    final fake = await mount(t);
    expect(inTile('Salle de bain', '60\u00a0%'), findsOneWidget);
    await t.tap(find.text('Salle de bain'));
    await t.pump();
    final call = serviceCalls(fake).single;
    expect('${call['domain']}.${call['service']}', 'homeassistant.turn_off');
    expect(call['service_data'], {
      'entity_id': ['light.toilet', 'light.shower', 'switch.bathroom_mirror'],
    });
    // at once, and still once HA has said so
    expect(inTile('Salle de bain', 'Éteint'), findsOneWidget);
    expect(fill(t, 'Salle de bain'), ArdoisePalette.day.surface);
    await t.pump(const Duration(milliseconds: 100));
    expect(inTile('Salle de bain', 'Éteint'), findsOneWidget);
    expect(serviceCalls(fake), hasLength(1));
  });

  testWidgets('an off room turns all on, no brightness forced', (t) async {
    final fake = await mount(t);
    await t.tap(find.text('Chambre 2'));
    await t.pump();
    final call = serviceCalls(fake).single;
    expect('${call['domain']}.${call['service']}', 'homeassistant.turn_on');
    expect(call['service_data'], {
      'entity_id': ['light.office'],
    });
    expect((call['service_data'] as Map).keys, ['entity_id']);
    expect(fill(t, 'Chambre 2'), ArdoisePalette.day.amber);
    await t.pump(const Duration(milliseconds: 100));
    expect(inTile('Chambre 2', 'Allumé'), findsOneWidget);
  });

  testWidgets('a tapped room keeps its new state until HA agrees, 3 s at most', (t) async {
    final fake = await mount(t);
    await t.tap(find.text('Séjour'));
    await t.pump();
    expect(inTile('Séjour', 'Éteint'), findsOneWidget);
    // one bulb does not follow: HA still says the room is on, and the tile
    // does not flick back while the others report
    fake.states['light.living_mid']!['state'] = 'on';
    await t.pump(const Duration(milliseconds: 100));
    expect(inTile('Séjour', 'Éteint'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 2800));
    expect(inTile('Séjour', 'Éteint'), findsOneWidget);
    // it never does: after 3 s the tile says what HA says
    await t.pump(const Duration(milliseconds: 200));
    expect(inTile('Séjour', '40\u00a0%'), findsOneWidget);
    expect(fill(t, 'Séjour'), ArdoisePalette.day.amber);
  });

  testWidgets('a room HA refuses shows what HA says at once', (t) async {
    final fake = await mount(t);
    fake.refuse.add('homeassistant.turn_off');
    // the connection logs the refusal: kept here, not printed
    final logged = <String?>[];
    final print = debugPrint;
    debugPrint = (m, {wrapWidth}) => logged.add(m);
    try {
      await t.tap(find.text('Salle de bain'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(serviceCalls(fake), hasLength(1));
      expect(inTile('Salle de bain', '60\u00a0%'), findsOneWidget);
      expect(fill(t, 'Salle de bain'), ArdoisePalette.day.amber);
    } finally {
      debugPrint = print;
    }
    expect(logged, ['call_service homeassistant.turn_off failed: Bad state: refused']);
  });

  testWidgets('a level HA refuses gives the header HA’s level back at once', (t) async {
    final fake = await mount(t);
    fake.refuse.add('script.turn_on');
    final logged = <String?>[];
    final print = debugPrint;
    debugPrint = (m, {wrapWidth}) => logged.add(m);
    try {
      await drag(t, -60);
      await t.pump(const Duration(milliseconds: 100));
      expect(serviceCalls(fake), hasLength(1));
      expect(level(t), 65);
    } finally {
      debugPrint = print;
    }
    expect(logged, ['call_service script.turn_on failed: Bad state: refused']);
  });

  testWidgets('slider: nothing sent while the finger is down, script on release', (t) async {
    final fake = await mount(t);
    expect(level(t), 65);
    final g = await t.startGesture(t.getCenter(find.byKey(slider)));
    await g.moveBy(const Offset(0, -60));
    await t.pump();
    expect(serviceCalls(fake), isEmpty);
    final p = level(t);
    expect(p, greaterThan(65));
    await g.moveBy(const Offset(0, -1));
    await t.pump(const Duration(milliseconds: 500));
    expect(serviceCalls(fake), isEmpty);
    await g.moveBy(const Offset(0, 1));
    await t.pump();
    expect(level(t), p);
    await g.up();
    await t.pump();
    final call = serviceCalls(fake).single;
    expect('${call['domain']}.${call['service']}', 'script.turn_on');
    expect(call['service_data'], {
      'entity_id': 'script.luminosite_generale',
      'variables': {'niveau': (p * 2.55).round()},
    });
  });

  testWidgets('slider: all the way down is niveau 0', (t) async {
    final fake = await mount(t);
    await drag(t, 400);
    expect(level(t), 0);
    expect(serviceCalls(fake).single['service_data'], {
      'entity_id': script,
      'variables': {'niveau': 0},
    });
  });

  testWidgets('the level let go stays until HA reports another, or for 3 s', (t) async {
    final fake = await mount(t);
    await drag(t, -60);
    final p = level(t);
    expect(p, greaterThan(65));
    // HA says something about the group, but not a new level: still p
    fake.push(general);
    await t.pump();
    await t.pump(const Duration(milliseconds: 2800));
    expect(level(t), p);
    // and never does: its level again
    await t.pump(const Duration(milliseconds: 300));
    expect(level(t), 65);
  });

  testWidgets('a new level from HA ends the hold at once', (t) async {
    final fake = await mount(t);
    await drag(t, -60);
    expect(level(t), greaterThan(65));
    fake.states[general]!['attributes'] = {'brightness': 128};
    fake.push(general);
    await t.pump();
    await t.pump();
    expect(level(t), 50);
  });

  testWidgets('nothing on: slider gray and inert, « Rien d’allumé »', (t) async {
    final fake = await mount(t, states: dark());
    expect(find.text('Rien d’allumé'), findsOneWidget);
    expect(find.textContaining('Général'), findsNothing);
    expect(find.byKey(fillKey), findsNothing);
    await drag(t, -100);
    expect(serviceCalls(fake), isEmpty);
    expect(find.text('Rien d’allumé'), findsOneWidget);
    for (final room in ['Séjour', 'Chambre 1', 'Chambre 2', 'Salle de bain']) {
      expect(inTile(room, 'Éteint'), findsOneWidget);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('a lamp off the page alone: every tile Éteint, the header its level', (t) async {
    await mount(t, states: {...dark(), general: st(general, 'on', {'brightness': 26})});
    expect(level(t), 10);
    for (final room in ['Séjour', 'Chambre 1', 'Chambre 2', 'Salle de bain']) {
      expect(inTile(room, 'Éteint'), findsOneWidget);
    }
    expect(find.byKey(fillKey), findsOneWidget);
  });

  testWidgets('missing entity: Indisponible, no gray box', (t) async {
    final fake = await mount(t, states: house({'light.master_bedroom': null, 'light.bed': null}));
    expect(inTile('Chambre 1', 'Indisponible'), findsOneWidget);
    await t.tap(find.text('Chambre 1'));
    await t.pump();
    expect(serviceCalls(fake), isEmpty);
    expect(inTile('Séjour', '70\u00a0%'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('no general entity: Indisponible in the header, the slider inert', (t) async {
    final fake = await mount(t, states: house({general: null}));
    expect(find.text('Indisponible'), findsOneWidget);
    expect(find.byKey(fillKey), findsNothing);
    await drag(t, -100);
    expect(serviceCalls(fake), isEmpty);
    // the rooms still work
    await t.tap(find.text('Chambre 2'));
    await t.pump(const Duration(milliseconds: 100));
    expect(serviceCalls(fake), hasLength(1));
    expect(inTile('Chambre 2', 'Allumé'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a card with nothing in it is no gray box', (t) async {
    await mount(t, cfg: const {'type': 'custom:ardoise-lumiere-card'});
    expect(find.text('Lumière'), findsOneWidget);
    expect(find.text('Indisponible'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('laid out as the mockup, whatever the text size', (t) async {
    for (final scale in [1.0, 1.4]) {
      await mount(t, textScale: scale);
      expect(t.getTopLeft(find.text('Lumière')), const Offset(24, 24));
      final names = ['Séjour', 'Chambre 1', 'Chambre 2', 'Salle de bain'];
      for (var i = 0; i < names.length; i++) {
        expect(t.getRect(tile(names[i])), Rect.fromLTWH(24, 66 + 97.0 * i, 280, 85), reason: names[i]);
      }
      expect(t.getRect(find.byKey(slider)), const Rect.fromLTWH(316, 66, 140, 376));
      // the level sits over the slider
      expect(t.getRect(find.text('Général 65\u00a0%')).left, 316);
      expect(t.getRect(find.text('Général 65\u00a0%')).width, 140);
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('at night: the night palette', (t) async {
    await mount(t, states: house({'sun.sun': st('sun.sun', 'below_horizon')}));
    expect(fill(t, 'Séjour'), ArdoisePalette.night.amber);
    expect(fill(t, 'Chambre 1'), ArdoisePalette.night.surface);
  });

  testWidgets('custom:ardoise-lumiere-card is this card in its frame', (t) async {
    await mountArdoise(t, house(), (env) => buildArdoiseCard({...config}, env)!);
    expect(find.descendant(of: find.byType(ArdoiseFrame), matching: find.byType(LumiereCard)), findsOneWidget);
    expect(find.byType(ArdoiseScope), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
