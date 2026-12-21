import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/cards/env.dart';
import 'package:nspanel_app/config/settings.dart';
import 'package:nspanel_app/ha/connection.dart';
import 'package:nspanel_app/ha/states.dart';
import 'package:nspanel_app/l10n/strings.dart';
import 'package:nspanel_app/ui/page_scope.dart';
import 'package:nspanel_app/ui/theme.dart';
import 'package:nspanel_app/util/text_scale.dart';

import '../connection_test.dart' show FakeHa;

/// An Ardoise card as the panel shows it: 480 × 480 at 1:1, French, page 0 of
/// a pager that is showing it ([active] false: the screensaver is up), and the
/// panel's text size at [textScale]. The house is [states], served by a
/// [FakeHa] over a real [HaConnection], so a service call round-trips.
///
/// [states] is handed to the fake as it is: change an entry and `push` it to
/// play a state change from HA. [forecast] is what the fake answers a
/// `weather/subscribe_forecast` with, for any weather entity; null refuses
/// it, as an older core does. It has to be there before the card subscribes,
/// which is why it is given here.
Future<(FakeHa, PanelEnv)> mountArdoise(
  WidgetTester t,
  Map<String, Map<String, dynamic>> states,
  Widget Function(PanelEnv env) build, {
  bool active = true,
  double textScale = 1,
  List<Map<String, dynamic>>? forecast,
}) async {
  t.view.physicalSize = const Size(480, 480);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);

  final fake = FakeHa(states)..forecast = forecast;
  final house = HaStates();
  final conn = HaConnection(
    transportFactory: () async => fake,
    token: 'good',
    states: house,
  );
  final ready = Completer<void>();
  conn.onReady = ready.complete;
  await conn.start();
  await ready.future;
  // not awaited: under fake async the socket's close never completes
  addTearDown(() => unawaited(conn.dispose()));

  final env = PanelEnv(
    states: house,
    conn: conn,
    settings: Settings(url: 'http://fake', token: 'test'),
  );
  // not disposed: the tree that listens outlives the test body
  final strings = ValueNotifier(Strings.fr);
  final shown = ValueNotifier(0);
  final awake = ValueNotifier(active);

  await t.pumpWidget(
    MaterialApp(
      theme: Ns.theme(),
      // as in the app: the language and the text size above the navigator,
      // so a sheet a card opens gets them too
      builder: (context, child) => L(
        strings: strings,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: textScale == 1 ? TextScaler.noScaling : PanelTextScaler(textScale),
          ),
          child: child!,
        ),
      ),
      home: Scaffold(
        body: PageScope(
          index: 0,
          shown: shown,
          awake: awake,
          child: build(env),
        ),
      ),
    ),
  );
  await t.pump();
  return (fake, env);
}

/// What the panel asked HA to do, in order: the `call_service` messages.
List<Map<String, dynamic>> serviceCalls(FakeHa f) =>
    [for (final m in f.sent) if (m['type'] == 'call_service') m];
