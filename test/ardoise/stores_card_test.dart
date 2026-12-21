import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/page.dart';
import 'package:nspanel_app/ardoise/palette.dart';
import 'package:nspanel_app/ardoise/registry.dart';
import 'package:nspanel_app/ardoise/scope.dart';
import 'package:nspanel_app/ardoise/stores_card.dart';
import 'package:nspanel_app/config/dashboard.dart';
import 'package:nspanel_app/ha/states.dart';
import 'package:nspanel_app/l10n/strings.dart';

import '../connection_test.dart' show FakeHa, st;
import 'harness.dart';

const bedroom = 'cover.bedroom';
const office = 'cover.office';
const kitchen = 'cover.kitchen';
const livingTv = 'cover.living_tv';
const livingCouch = 'cover.living_couch';

/// The dashboard's own card (config/dashboards/ecran-entree.yaml): only the
/// kitchen's blind has a travel time, as it never reports moving.
const config = <String, dynamic>{
  'type': 'custom:ardoise-stores-card',
  'covers': [
    {
      'name': 'Chambre 1',
      'entities': [bedroom],
    },
    {
      'name': 'Chambre 2',
      'entities': [office],
    },
    {
      'name': 'Cuisine',
      'entities': [kitchen],
      'travel': 40,
    },
    {
      'name': 'Séjour',
      'entities': [livingTv, livingCouch],
    },
  ],
};

/// [config] with the row [name] given a [travel] time.
CardConfig withTravel(String name, num travel) => {
  ...config,
  'covers': [
    for (final c in config['covers'] as List)
      if ((c as Map)['name'] == name) {...c, 'travel': travel} else c,
  ],
};

/// A cover as HA has it: the state, and the position when it gives one.
Map<String, dynamic> cover(String id, String state, [int? position]) =>
    st(id, state, {'current_position': ?position, 'supported_features': 15});

/// A December afternoon: both bedrooms open, the kitchen at 40 %, the living
/// room's two blinds closed. [change] replaces entities, and a null takes
/// one out.
Map<String, Map<String, dynamic>> house([Map<String, Map<String, dynamic>?> change = const {}]) {
  final h = <String, Map<String, dynamic>>{
    'sun.sun': st('sun.sun', 'above_horizon'),
    bedroom: cover(bedroom, 'open', 100),
    office: cover(office, 'open', 100),
    kitchen: cover(kitchen, 'open', 40),
    livingTv: cover(livingTv, 'closed', 0),
    livingCouch: cover(livingCouch, 'closed', 0),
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
      child: ArdoiseFrame(child: StoresCard(config: cfg, env: env)),
    ),
    textScale: textScale,
  );
  return fake;
}

Finder row(String name) => find.byKey(ValueKey('cover-$name'));
Finder inRow(String name, String text) => find.descendant(of: row(name), matching: find.text(text));
Finder up(String name) => find.byKey(Key('up-$name'));
Finder down(String name) => find.byKey(Key('down-$name'));
Finder stop(String name) => find.byKey(Key('stop-$name'));

/// How much of the pictogram the slats cover: 0 open, 1 closed.
double slats(WidgetTester t, String name) =>
    t.widget<Transform>(find.byKey(ValueKey('slats-$name'))).transform.entry(1, 1);

/// The fill of [f]: the row's own box, or a button's.
Color? fillOf(WidgetTester t, Finder f) =>
    (t.widget<DecoratedBox>(find.descendant(of: f, matching: find.byType(DecoratedBox), matchRoot: true).first).decoration
            as BoxDecoration)
        .color;

Color inkOf(WidgetTester t, Finder f) =>
    (t.widget<CustomPaint>(find.descendant(of: f, matching: find.byType(CustomPaint)).first).painter! as dynamic).color
        as Color;

String called(Map<String, dynamic> call) => '${call['domain']}.${call['service']}';

/// [id] is [state] in HA now, at [position] if given, and the page drawn
/// again: one pump for the socket, one for the frame.
Future<void> report(WidgetTester t, FakeHa fake, String id, String state, [int? position]) async {
  fake.states[id] = cover(id, state, position);
  fake.push(id);
  await t.pump();
  await t.pump();
}

Future<void> touch(WidgetTester t, Finder button) async {
  await t.tap(button);
  await t.pump();
}

void main() {
  test('coverRowState labels', () {
    // as the plan writes it, word for word
    // ignore: use_null_aware_elements
    HaState c(String s, [int? p]) => HaState(entityId: 'cover.x', state: s, attributes: {if (p != null) 'current_position': p});
    expect(coverRowState(Strings.fr, [c('open', 100)]).label, 'Ouvert');
    expect(coverRowState(Strings.fr, [c('closed', 0)]).label, 'Fermé');
    expect(coverRowState(Strings.fr, [c('open', 40)]).label, 'Ouvert à 40\u00a0%');
    expect(coverRowState(Strings.fr, [c('opening', 40)]).motion, CoverMotion.opening);
    expect(coverRowState(Strings.fr, [c('open')]).label, 'Ouvert');
    expect(coverRowState(Strings.fr, [c('open', 100), c('closed', 0)]).label, 'Ouvert à 50\u00a0%');
    expect(coverRowState(Strings.fr, [c('open', 100), c('closing', 60)]).motion, CoverMotion.closing);
    expect(coverRowState(Strings.fr, [c('closed', 0)], local: CoverMotion.opening).label, 'S’ouvre…');
  });

  test('coverRowState: HA’s motion over the page’s, missing covers, rounding', () {
    HaState c(String s, [int? p]) => HaState(entityId: 'cover.x', state: s, attributes: {'current_position': ?p});
    // HA says it moves: that, whatever the page asked
    expect(coverRowState(Strings.fr, [c('closing', 60)], local: CoverMotion.opening).label, 'Se ferme…');
    expect(coverRowState(Strings.fr, [c('closed')]).openFraction, 0);
    expect(coverRowState(Strings.fr, [c('open', 40)]).openFraction, 0.4);
    // one of two gone: the other's position, not a gray row
    expect(
      coverRowState(Strings.fr, [null, c('open', 30)]),
      const CoverRowState(label: 'Ouvert à 30\u00a0%', openFraction: 0.3, motion: CoverMotion.none, broken: false),
    );
    expect(coverRowState(Strings.fr, [c('unavailable', 30), c('closed', 0)]).label, 'Fermé');
    // all gone: Indisponible, and no motion even one the page asked for
    expect(
      coverRowState(Strings.fr, [null, c('unknown')], local: CoverMotion.closing),
      const CoverRowState(label: 'Indisponible', openFraction: null, motion: CoverMotion.none, broken: true),
    );
    expect(coverRowState(Strings.fr, const []).broken, isTrue);
    // 99,5 % is « Ouvert », never « Ouvert à 100 % »
    expect(coverRowState(Strings.fr, [c('open', 100), c('open', 99)]).label, 'Ouvert');
    expect(coverRowState(Strings.fr, [c('open', 1), c('closed', 0)]).label, 'Ouvert à 1\u00a0%');
  });

  testWidgets('rows: Ouvert, Ouvert à 40 %, Fermé', (t) async {
    await mount(t);
    expect(find.text('Stores'), findsOneWidget);
    expect(inRow('Chambre 1', 'Ouvert'), findsOneWidget);
    expect(inRow('Chambre 2', 'Ouvert'), findsOneWidget);
    expect(inRow('Cuisine', 'Ouvert à 40\u00a0%'), findsOneWidget);
    expect(inRow('Séjour', 'Fermé'), findsOneWidget);
    expect(find.byKey(const Key('stop-Séjour')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Séjour: both covers get the same order', (t) async {
    final fake = await mount(t);
    await touch(t, up('Séjour'));
    final call = serviceCalls(fake).single;
    expect(called(call), 'cover.open_cover');
    expect(call['service_data'], {
      'entity_id': ['cover.living_tv', 'cover.living_couch'],
    });
    await touch(t, down('Chambre 2'));
    expect(called(serviceCalls(fake).last), 'cover.close_cover');
    expect(serviceCalls(fake).last['service_data'], {
      'entity_id': [office],
    });
  });

  testWidgets('Séjour: the mean of its two, moving while either moves', (t) async {
    final fake = await mount(t, states: house({livingTv: cover(livingTv, 'open', 100)}));
    expect(inRow('Séjour', 'Ouvert à 50\u00a0%'), findsOneWidget);
    expect(slats(t, 'Séjour'), closeTo(0.5, 1e-9));
    await report(t, fake, livingCouch, 'opening', 20);
    expect(inRow('Séjour', 'S’ouvre…'), findsOneWidget);
    expect(find.descendant(of: up('Séjour'), matching: stop('Séjour')), findsOneWidget);
    await report(t, fake, livingCouch, 'open', 100);
    expect(inRow('Séjour', 'Ouvert'), findsOneWidget);
    expect(stop('Séjour'), findsNothing);
  });

  testWidgets('touching the lit button again stops it', (t) async {
    final fake = await mount(t, cfg: withTravel('Séjour', 20));
    await touch(t, up('Séjour'));
    expect(inRow('Séjour', 'S’ouvre…'), findsOneWidget);
    expect(find.descendant(of: up('Séjour'), matching: stop('Séjour')), findsOneWidget);
    expect(find.descendant(of: down('Séjour'), matching: stop('Séjour')), findsNothing);
    await touch(t, up('Séjour'));
    final calls = serviceCalls(fake);
    expect(calls.map(called), ['cover.open_cover', 'cover.stop_cover']);
    expect(calls.last['service_data'], {
      'entity_id': [livingTv, livingCouch],
    });
    // stopped: what HA says, at once
    expect(inRow('Séjour', 'Fermé'), findsOneWidget);
    expect(stop('Séjour'), findsNothing);
  });

  testWidgets('no travel reported: motion shown for travel seconds', (t) async {
    final fake = await mount(t, cfg: withTravel('Séjour', 20));
    await touch(t, up('Séjour'));
    await t.pump(const Duration(seconds: 19));
    expect(inRow('Séjour', 'S’ouvre…'), findsOneWidget);
    expect(stop('Séjour'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(inRow('Séjour', 'Fermé'), findsOneWidget);
    expect(stop('Séjour'), findsNothing);
    expect(serviceCalls(fake), hasLength(1));
  });

  testWidgets('Cuisine: HA shows it closed at once, the row says « Se ferme… » for its 40 s', (t) async {
    final fake = await mount(t);
    await touch(t, down('Cuisine'));
    expect(called(serviceCalls(fake).single), 'cover.close_cover');
    expect(serviceCalls(fake).single['service_data'], {
      'entity_id': [kitchen],
    });
    await report(t, fake, kitchen, 'closed', 0);
    expect(inRow('Cuisine', 'Se ferme…'), findsOneWidget);
    expect(find.descendant(of: down('Cuisine'), matching: stop('Cuisine')), findsOneWidget);
    // the pictogram follows HA's position
    await t.pump(const Duration(milliseconds: 400));
    expect(slats(t, 'Cuisine'), 1);
    await t.pump(const Duration(seconds: 39));
    expect(inRow('Cuisine', 'Se ferme…'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    expect(inRow('Cuisine', 'Fermé'), findsOneWidget);
    expect(stop('Cuisine'), findsNothing);
  });

  testWidgets('the opposite button mid-motion: the opposite order, its own full travel', (t) async {
    final fake = await mount(t);
    await touch(t, down('Cuisine'));
    await t.pump(const Duration(seconds: 30));
    await touch(t, up('Cuisine'));
    expect(serviceCalls(fake).map(called), ['cover.close_cover', 'cover.open_cover']);
    expect(serviceCalls(fake).last['service_data'], {
      'entity_id': [kitchen],
    });
    expect(inRow('Cuisine', 'S’ouvre…'), findsOneWidget);
    expect(find.descendant(of: up('Cuisine'), matching: stop('Cuisine')), findsOneWidget);
    expect(find.descendant(of: down('Cuisine'), matching: stop('Cuisine')), findsNothing);
    // 40 s from the second touch, not the first
    await t.pump(const Duration(seconds: 39));
    expect(inRow('Cuisine', 'S’ouvre…'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(inRow('Cuisine', 'Ouvert à 40\u00a0%'), findsOneWidget);
    expect(serviceCalls(fake), hasLength(2));
  });

  testWidgets('no travel: the touch shows the motion for 3 s when HA reports none', (t) async {
    final fake = await mount(t);
    await touch(t, up('Séjour'));
    expect(inRow('Séjour', 'S’ouvre…'), findsOneWidget);
    expect(find.descendant(of: up('Séjour'), matching: stop('Séjour')), findsOneWidget);
    await t.pump(const Duration(milliseconds: 2900));
    expect(inRow('Séjour', 'S’ouvre…'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 200));
    expect(inRow('Séjour', 'Fermé'), findsOneWidget);
    expect(stop('Séjour'), findsNothing);
    expect(serviceCalls(fake), hasLength(1));
  });

  testWidgets('no travel: once HA reports the motion, HA alone says when it ends', (t) async {
    final fake = await mount(t);
    await touch(t, up('Séjour'));
    await t.pump(const Duration(milliseconds: 300));
    await report(t, fake, livingTv, 'opening', 10);
    await report(t, fake, livingCouch, 'opening', 10);
    expect(inRow('Séjour', 'S’ouvre…'), findsOneWidget);
    // stopped half way within the 3 s: shown at once, not held
    await report(t, fake, livingTv, 'open', 50);
    await report(t, fake, livingCouch, 'open', 50);
    expect(inRow('Séjour', 'Ouvert à 50\u00a0%'), findsOneWidget);
    expect(stop('Séjour'), findsNothing);
    // and a motion HA reports lasts as long as HA says, past the 3 s
    await report(t, fake, livingTv, 'closing', 50);
    await t.pump(const Duration(seconds: 10));
    expect(inRow('Séjour', 'Se ferme…'), findsOneWidget);
    expect(find.descendant(of: down('Séjour'), matching: stop('Séjour')), findsOneWidget);
  });

  testWidgets('a motion HA reports: its button lit, a touch on it stops both', (t) async {
    final fake = await mount(t);
    await report(t, fake, livingTv, 'closing', 30);
    expect(inRow('Séjour', 'Se ferme…'), findsOneWidget);
    expect(find.descendant(of: down('Séjour'), matching: stop('Séjour')), findsOneWidget);
    await touch(t, down('Séjour'));
    final call = serviceCalls(fake).single;
    expect(called(call), 'cover.stop_cover');
    expect(call['service_data'], {
      'entity_id': [livingTv, livingCouch],
    });
    await report(t, fake, livingTv, 'open', 30);
    expect(inRow('Séjour', 'Ouvert à 15\u00a0%'), findsOneWidget);
    expect(stop('Séjour'), findsNothing);
  });

  testWidgets('a refused order ends the motion shown at once', (t) async {
    final fake = await mount(t);
    fake.refuse.add('cover.close_cover');
    // the connection logs the refusal: kept here, not printed
    final logged = <String?>[];
    final print = debugPrint;
    debugPrint = (m, {wrapWidth}) => logged.add(m);
    try {
      await touch(t, down('Cuisine'));
      await t.pump(const Duration(milliseconds: 100));
      expect(serviceCalls(fake), hasLength(1));
      expect(inRow('Cuisine', 'Ouvert à 40\u00a0%'), findsOneWidget);
      expect(stop('Cuisine'), findsNothing);
    } finally {
      debugPrint = print;
    }
    expect(logged, ['call_service cover.close_cover failed: Bad state: refused']);
  });

  testWidgets('nothing sent while the finger is down, nor when it slides off', (t) async {
    final fake = await mount(t);
    final g = await t.startGesture(t.getCenter(down('Chambre 1')));
    await t.pump(const Duration(seconds: 1));
    expect(serviceCalls(fake), isEmpty);
    expect(inRow('Chambre 1', 'Ouvert'), findsOneWidget);
    await g.up();
    await t.pump();
    final call = serviceCalls(fake).single;
    expect(called(call), 'cover.close_cover');
    expect(call['service_data'], {
      'entity_id': [bedroom],
    });
    expect(inRow('Chambre 1', 'Se ferme…'), findsOneWidget);
    // a swipe to the next page that starts on a button
    final s = await t.startGesture(t.getCenter(up('Chambre 2')));
    await s.moveBy(const Offset(-120, 0));
    await t.pump();
    await s.up();
    await t.pump();
    expect(serviceCalls(fake), hasLength(1));
    expect(inRow('Chambre 2', 'Ouvert'), findsOneWidget);
  });

  testWidgets('pictogram: slats over 1 − the open fraction of its height', (t) async {
    final fake = await mount(t);
    expect(slats(t, 'Chambre 1'), 0);
    expect(slats(t, 'Cuisine'), closeTo(0.6, 1e-9));
    expect(slats(t, 'Séjour'), 1);
    await report(t, fake, kitchen, 'open', 70);
    await t.pump(const Duration(milliseconds: 400));
    expect(slats(t, 'Cuisine'), closeTo(0.3, 1e-9));
    // drawn from the top, as a blind comes down
    expect(t.widget<Transform>(find.byKey(const ValueKey('slats-Cuisine'))).alignment, Alignment.topCenter);
  });

  testWidgets('pictogram: the slats move in a layer of their own', (t) async {
    await mount(t);
    for (final name in ['Chambre 1', 'Chambre 2', 'Cuisine', 'Séjour']) {
      final boundary = find.descendant(of: find.byKey(ValueKey('picto-$name')), matching: find.byType(RepaintBoundary));
      expect(boundary, findsOneWidget, reason: name);
      // outside the tween: its 300 ms re-record the pictogram, not the page
      expect(find.descendant(of: boundary, matching: find.byType(TweenAnimationBuilder<double>)), findsOneWidget,
          reason: name);
    }
  });

  testWidgets('missing entity: Indisponible, no gray box', (t) async {
    final fake = await mount(t, states: house({kitchen: null}));
    expect(inRow('Cuisine', 'Indisponible'), findsOneWidget);
    expect(find.text('Cuisine'), findsOneWidget);
    await touch(t, up('Cuisine'));
    await touch(t, down('Cuisine'));
    await t.pump(const Duration(seconds: 1));
    expect(serviceCalls(fake), isEmpty);
    expect(inRow('Cuisine', 'Indisponible'), findsOneWidget);
    expect(stop('Cuisine'), findsNothing);
    // the other rows still work
    await touch(t, down('Chambre 1'));
    expect(serviceCalls(fake), hasLength(1));
    expect(t.takeException(), isNull);
  });

  testWidgets('one of Séjour’s two missing: the other answers', (t) async {
    final fake = await mount(t, states: house({livingCouch: null}));
    expect(inRow('Séjour', 'Fermé'), findsOneWidget);
    await touch(t, up('Séjour'));
    // both asked: the one HA does not have is HA's business
    expect(serviceCalls(fake).single['service_data'], {
      'entity_id': [livingTv, livingCouch],
    });
    expect(t.takeException(), isNull);
  });

  testWidgets('an unavailable cover: Indisponible, grayed, its buttons inert', (t) async {
    final fake = await mount(t, states: house({bedroom: cover(bedroom, 'unavailable', 100)}));
    expect(inRow('Chambre 1', 'Indisponible'), findsOneWidget);
    expect(t.widget<Text>(find.text('Chambre 1')).style!.color, ArdoisePalette.day.muted);
    expect(t.widget<Text>(find.text('Chambre 2')).style!.color, ArdoisePalette.day.text);
    expect(inkOf(t, up('Chambre 1')), ArdoisePalette.day.muted);
    expect(inkOf(t, up('Chambre 2')), ArdoisePalette.day.text);
    await touch(t, up('Chambre 1'));
    await touch(t, down('Chambre 1'));
    expect(serviceCalls(fake), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('colours: the button of the motion amber with a dark stop, the others plain', (t) async {
    await mount(t);
    await touch(t, down('Cuisine'));
    expect(fillOf(t, row('Cuisine')), ArdoisePalette.day.surface);
    expect(fillOf(t, down('Cuisine')), ArdoisePalette.day.amber);
    expect(inkOf(t, stop('Cuisine')), ArdoisePalette.day.onAmber);
    expect(fillOf(t, up('Cuisine')), ArdoisePalette.day.button);
    expect(inkOf(t, up('Cuisine')), ArdoisePalette.day.text);
    expect(fillOf(t, down('Séjour')), ArdoisePalette.day.button);
  });

  testWidgets('at night: the night palette', (t) async {
    await mount(t, states: house({'sun.sun': st('sun.sun', 'below_horizon')}));
    await touch(t, up('Séjour'));
    expect(fillOf(t, row('Séjour')), ArdoisePalette.night.surface);
    expect(fillOf(t, up('Séjour')), ArdoisePalette.night.amber);
    expect(fillOf(t, down('Séjour')), ArdoisePalette.night.button);
    expect(inkOf(t, down('Séjour')), ArdoisePalette.night.text);
  });

  testWidgets('a card with nothing in it is no gray box', (t) async {
    await mount(t, cfg: const {'type': 'custom:ardoise-stores-card'});
    expect(find.text('Stores'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('laid out as the mockup, whatever the text size', (t) async {
    for (final scale in [1.0, 1.4]) {
      await mount(t, textScale: scale);
      expect(t.getTopLeft(find.text('Stores')), const Offset(24, 24));
      final names = ['Chambre 1', 'Chambre 2', 'Cuisine', 'Séjour'];
      for (var i = 0; i < names.length; i++) {
        final n = names[i];
        final top = 64 + 92.0 * i;
        expect(t.getRect(row(n)), Rect.fromLTWH(24, top, 432, 82), reason: n);
        expect(t.getRect(find.byKey(ValueKey('picto-$n'))), Rect.fromLTWH(42, top + 22, 30, 38), reason: n);
        expect(t.getRect(up(n)), Rect.fromLTWH(317, top + 13, 56, 56), reason: n);
        expect(t.getRect(down(n)), Rect.fromLTWH(387, top + 13, 56, 56), reason: n);
        expect(t.getTopLeft(find.text(n)), Offset(86, top + 18), reason: n);
        expect(t.getRect(find.text(n)).height, 23, reason: n);
      }
      expect(t.getTopLeft(find.text('Ouvert à 40\u00a0%')), Offset(86, 64 + 92.0 * 2 + 45));
      expect(t.getRect(find.text('Fermé')).height, 19);
      // the last row ends above the dots' strip
      expect(t.getRect(row('Séjour')).bottom, lessThanOrEqualTo(480 - ArdoiseFrame.safeStrip));
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('leaving the page mid-motion leaves no timer behind', (t) async {
    await mount(t);
    // the kitchen's 40 s and the living room's 3 s both running
    await touch(t, down('Cuisine'));
    await touch(t, up('Séjour'));
    await t.pumpWidget(const SizedBox());
    expect(find.byType(StoresCard), findsNothing);
    // flutter_test fails the test on a timer still pending at its end
  });

  testWidgets('custom:ardoise-stores-card is this card in its frame', (t) async {
    await mountArdoise(t, house(), (env) => buildArdoiseCard({...config}, env)!);
    expect(find.descendant(of: find.byType(ArdoiseFrame), matching: find.byType(StoresCard)), findsOneWidget);
    expect(find.byType(ArdoiseScope), findsOneWidget);
    expect(inRow('Séjour', 'Fermé'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
