import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/page.dart';
import 'package:nspanel_app/ardoise/palette.dart';
import 'package:nspanel_app/ardoise/registry.dart';
import 'package:nspanel_app/ardoise/scope.dart';
import 'package:nspanel_app/cards/registry.dart';
import 'package:nspanel_app/config/dashboard.dart';
import 'package:nspanel_app/ui/pager.dart';

import '../connection_test.dart' show st;
import 'harness.dart';

void panel(WidgetTester t) {
  t.view.physicalSize = const Size(480, 480);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Widget ltr(Widget child) => Directionality(textDirection: TextDirection.ltr, child: child);

Color? dotColor(WidgetTester t, int i) =>
    (t.widget<Container>(find.byKey(Key('ardoise-dot-$i'))).decoration as BoxDecoration?)?.color;

Color background(WidgetTester t) => t
    .widget<ColoredBox>(find.descendant(of: find.byType(ArdoiseFrame), matching: find.byType(ColoredBox)).first)
    .color;

void main() {
  testWidgets('a bleed page fills 480×480, the others keep the 12 px margin', (t) async {
    panel(t);
    await t.pumpWidget(ltr(PanelPager(
      showDots: false,
      bleed: const {0},
      pages: const [SizedBox.expand(key: Key('p0')), SizedBox.expand(key: Key('p1'))],
    )));
    expect(t.getSize(find.byKey(const Key('p0'))), const Size(480, 480));
    await t.drag(find.byType(PageView), const Offset(-300, 0));
    await t.pumpAndSettle();
    expect(t.getSize(find.byKey(const Key('p1'))), const Size(456, 456));
    expect(t.getTopLeft(find.byKey(const Key('p1'))), const Offset(12, 12));
  });

  testWidgets('without bleed every page keeps its margin, dots or not', (t) async {
    panel(t);
    await t.pumpWidget(ltr(PanelPager(
      pages: const [SizedBox.expand(key: Key('p0')), SizedBox.expand(key: Key('p1'))],
    )));
    // the pager's own dots take the bottom 26 px, as before
    expect(t.getSize(find.byKey(const Key('p0'))), const Size(456, 442));
  });

  test('isArdoisePage', () {
    final pages = pagesFromLovelace({
      'views': [
        {
          'type': 'panel',
          'cards': [
            {
              'type': 'custom:nspanel-swipe-card',
              'dots': false,
              'cards': [
                {'type': 'custom:ardoise-accueil-card'},
                {
                  'type': 'vertical-stack',
                  'cards': [
                    {'type': 'custom:nspanel-clock-card'},
                  ],
                },
              ],
            },
          ],
        },
      ],
    });
    expect(pages.map(isArdoisePage), [true, false]);
    // one card that is the whole page, or it is not an Ardoise page
    expect(
      isArdoisePage(const PanelPage([
        {'type': 'custom:ardoise-accueil-card'},
        {'type': 'custom:nspanel-clock-card'},
      ])),
      isFalse,
    );
    expect(isArdoisePage(const PanelPage([])), isFalse);
    expect(isArdoisePage(const PanelPage([{'type': 'ardoise-lumiere-card'}])), isTrue);
    expect(isArdoisePage(const PanelPage([{'type': 'custom:nspanel-ardoise-card'}])), isFalse);
    // the four cards, and nothing else that starts the same: a typo is an
    // ordinary page that says what it cannot draw, with its margin, and no
    // return to the home page
    for (final type in ['accueil', 'lumiere', 'chauffage', 'stores']) {
      expect(isArdoisePage(PanelPage([{'type': 'custom:ardoise-$type-card'}])), isTrue, reason: type);
    }
    expect(isArdoisePage(const PanelPage([{'type': 'custom:ardoise-acceuil-card'}])), isFalse);
    expect(isArdoisePage(const PanelPage([{'type': 'custom:ardoise-nothing-card'}])), isFalse);
  });

  testWidgets('frame: no text scaling, own dots', (t) async {
    panel(t);
    TextScaler? seen;
    await t.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(480, 480), textScaler: TextScaler.linear(1.4)),
      child: ltr(ArdoisePageInfo(
        index: 1,
        count: 4,
        child: ArdoiseFrame(
          child: Builder(builder: (c) {
            seen = MediaQuery.textScalerOf(c);
            return const SizedBox.expand(key: Key('card'));
          }),
        ),
      )),
    ));
    expect(seen, TextScaler.noScaling);
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(Key('ardoise-dot-$i')), findsOneWidget);
    }
    expect(find.byKey(const Key('ardoise-dot-4')), findsNothing);

    // the whole panel, in the background colour (night: no scope above)
    expect(t.getSize(find.byType(ArdoiseFrame)), const Size(480, 480));
    expect(background(t), ArdoisePalette.night.background);

    // the mockup's margins: 24 px around, and the bottom 28 px left to the
    // dots - no card reaches the strip the adb swipes use
    expect(t.getRect(find.byKey(const Key('card'))), const Rect.fromLTRB(24, 24, 456, 452));

    // the mockup's dots: 6 px tall, 8 apart, centred, 18 px off the bottom;
    // this page's is an 18 px bar in `text`, the others 6 px in `dot`
    expect(t.getRect(find.byKey(const Key('ardoise-dot-0'))), const Rect.fromLTRB(210, 456, 216, 462));
    expect(t.getRect(find.byKey(const Key('ardoise-dot-1'))), const Rect.fromLTRB(224, 456, 242, 462));
    expect(t.getRect(find.byKey(const Key('ardoise-dot-2'))), const Rect.fromLTRB(250, 456, 256, 462));
    expect(t.getRect(find.byKey(const Key('ardoise-dot-3'))), const Rect.fromLTRB(264, 456, 270, 462));
    expect(dotColor(t, 1), ArdoisePalette.night.text);
    for (final i in [0, 2, 3]) {
      expect(dotColor(t, i), ArdoisePalette.night.dot);
    }

    // the dots are a picture, not a control
    expect(find.ancestor(of: find.byKey(const Key('ardoise-dot-0')), matching: find.byType(IgnorePointer)),
        findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('frame: no page info, no dots', (t) async {
    panel(t);
    await t.pumpWidget(ltr(const ArdoiseFrame(child: SizedBox.expand())));
    expect(find.byKey(const Key('ardoise-dot-0')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('frame: an Ardoise card in a stack is 480 tall, not an infinite height', (t) async {
    // a misconfigured dashboard: an Ardoise card inside a page of cards
    panel(t);
    await t.pumpWidget(ltr(SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: const [ArdoiseFrame(child: SizedBox.expand())],
      ),
    )));
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byType(ArdoiseFrame)), const Size(480, 480));
  });

  testWidgets('frame: by day, the day colours', (t) async {
    await mountArdoise(
      t,
      {'sun.sun': st('sun.sun', 'above_horizon')},
      (env) => ArdoiseScope(
        states: env.states,
        child: const ArdoisePageInfo(index: 0, count: 2, child: ArdoiseFrame(child: SizedBox.expand())),
      ),
    );
    expect(background(t), ArdoisePalette.day.background);
    expect(dotColor(t, 0), ArdoisePalette.day.text);
    expect(dotColor(t, 1), ArdoisePalette.day.dot);
    expect(t.getSize(find.byType(ArdoiseFrame)), const Size(480, 480));
  });

  testWidgets('registry: the four Ardoise cards and no other; the main registry says what it cannot draw', (t) async {
    await mountArdoise(t, {}, (env) {
      // the set a page is told apart by is the set the registry draws
      for (final type in ardoiseCardTypes) {
        expect(buildArdoiseCard({'type': 'custom:$type'}, env), isNotNull, reason: type);
      }
      expect(ardoiseCardTypes, hasLength(4));
      expect(buildArdoiseCard({'type': 'custom:ardoise-nothing-card'}, env), isNull);
      expect(buildArdoiseCard({'type': 'custom:nspanel-light-card'}, env), isNull);
      return buildCard({'type': 'custom:ardoise-nothing-card'}, env);
    });
    expect(find.byType(UnsupportedCard), findsOneWidget);
    expect(find.text('Not rendered here: custom:ardoise-nothing-card'), findsOneWidget);
  });
}
