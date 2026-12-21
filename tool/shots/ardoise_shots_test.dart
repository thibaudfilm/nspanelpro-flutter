// Renders the four Ardoise pages (Accueil, Lumière, Chauffage, Stores) at the
// panel's 480x480, by day and at night, with the real fonts, for holding them
// next to the designer's mockup without a panel in a rented flat. Not part of
// `flutter test` (it lives outside test/):
//
//   flutter test tool/shots/ardoise_shots_test.dart --dart-define=SHOTS=<dir>
//
// PNGs land in <dir>: accueil-jour.png, accueil-nuit.png, lumiere-jour.png, …
// stores-nuit.png. Fonts come from the repo: Albert Sans from assets/fonts,
// Material Design Icons from the vendored package.
//
// The house is the mockup's: −2° and « Éclaircies, jusqu’à 4° »; the living
// room at 70 %, the bathroom at 60 %, the general level at 65 %; the living
// room at 20,0° and heating, reading 19,6°; the kitchen blind open at 40 %,
// the living room's closed. Day and night differ by `sun.sun` and by what
// the mockup's night board shows: the clock (08:12 / 21:47) and the bedroom
// blinds (open / closed). The weather icon is frozen at the start of its loop.
//
// The card is handed a Tuesday 15 December in 2037 - the mockup's date line -
// because the forecast feed keeps only the slots that are not over by the
// real clock, and the card picks its slot by its own: a past date would show
// the condition alone.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/accueil_card.dart';
import 'package:nspanel_app/ardoise/chauffage_card.dart';
import 'package:nspanel_app/ardoise/lumiere_card.dart';
import 'package:nspanel_app/ardoise/page.dart';
import 'package:nspanel_app/ardoise/scope.dart';
import 'package:nspanel_app/ardoise/stores_card.dart';
import 'package:nspanel_app/cards/env.dart';
import 'package:nspanel_app/config/dashboard.dart';
import 'package:nspanel_app/config/settings.dart';
import 'package:nspanel_app/ha/connection.dart';
import 'package:nspanel_app/ha/states.dart';
import 'package:nspanel_app/ha/transport.dart';
import 'package:nspanel_app/l10n/strings.dart';
import 'package:nspanel_app/ui/page_scope.dart';
import 'package:nspanel_app/ui/theme.dart';

const _out = String.fromEnvironment('SHOTS');

// ---- fonts -------------------------------------------------------------------

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File(f).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

var _fontsLoaded = false;

/// Albert Sans at the four weights the app bundles (pubspec.yaml), and the
/// icon font; `flutter test` runs from the package root.
Future<void> _fonts() async {
  if (_fontsLoaded) return;
  await _font('AlbertSans', [
    for (final w in ['ExtraLight', 'Regular', 'SemiBold', 'Bold']) 'assets/fonts/AlbertSans-$w.ttf',
  ]);
  await _font('packages/material_design_icons_flutter/Material Design Icons', [
    'vendor/material_design_icons_flutter/lib/fonts/materialdesignicons-webfont.ttf',
  ]);
  _fontsLoaded = true;
}

// ---- the house ---------------------------------------------------------------

Map<String, dynamic> _st(String id, String state, [Map<String, dynamic>? attrs]) =>
    {'entity_id': id, 'state': state, 'attributes': attrs ?? <String, dynamic>{}};

Map<String, dynamic> _lamp(String id, int? brightness) => brightness == null
    ? _st(id, 'off', {'supported_color_modes': ['brightness']})
    : _st(id, 'on', {'brightness': brightness, 'color_mode': 'brightness', 'supported_color_modes': ['brightness']});

Map<String, dynamic> _tado(String id, {required double setpoint, required double current, required bool heating}) =>
    _st(id, 'heat', {
      'hvac_modes': ['off', 'auto', 'heat'],
      'min_temp': 5,
      'max_temp': 25,
      'target_temp_step': 0.5,
      'temperature': setpoint,
      'current_temperature': current,
      'hvac_action': heating ? 'heating' : 'idle',
    });

Map<String, dynamic> _sensor(String id, String value) =>
    _st(id, value, {'unit_of_measurement': '°C', 'device_class': 'temperature'});

Map<String, dynamic> _blind(String id, int position) =>
    _st(id, position == 0 ? 'closed' : 'open', {'current_position': position});

/// 70 % is 179 of 255 and 60 % is 153; the group is the mean of the four
/// lamps on, 166, 65 %.
Map<String, Map<String, dynamic>> _house({required bool day}) {
  final states = [
    _st('sun.sun', day ? 'above_horizon' : 'below_horizon'),
    // Accueil
    _st('weather.meteosuisse_lens', 'partlycloudy', {'temperature': -2, 'temperature_unit': '°C'}),
    _sensor('sensor.lens_temperature', '-2.0'),
    _st('input_boolean.appartement_vide', 'off'),
    _st('script.luminosite_generale', 'off'),
    // Lumière: the living room and the bathroom on, the bedrooms off
    _lamp('light.toutes_les_lumieres', 166),
    _lamp('light.bar', 179),
    _lamp('light.living_up', 179),
    _lamp('light.living_mid', null),
    _lamp('light.living_down', null),
    _lamp('light.floor_lamp_kitchen', null),
    _lamp('light.master_bedroom', null),
    _lamp('light.bed', null),
    _lamp('light.office', null),
    _lamp('light.toilet', 153),
    _lamp('light.shower', 153),
    _st('switch.bathroom_mirror', 'off'),
    // Chauffage: the mockup's three zones
    _tado('climate.salon', setpoint: 20, current: 19.6, heating: true),
    _sensor('sensor.salon_temperature', '19.6'),
    _tado('climate.chambre', setpoint: 19, current: 18.9, heating: false),
    _sensor('sensor.chambre_principale_chambre_sud_temperature', '18.9'),
    _tado('climate.bureau', setpoint: 18, current: 18.4, heating: false),
    _sensor('sensor.chambre_amis_chambre_nord_temperature', '18.4'),
    // Stores: the bedrooms open by day and closed at night, as on the
    // mockup's boards; the kitchen at 40 %, the living room closed
    _blind('cover.bedroom', day ? 100 : 0),
    _blind('cover.office', day ? 100 : 0),
    _blind('cover.kitchen', 40),
    _blind('cover.living_tv', 0),
    _blind('cover.living_couch', 0),
  ];
  return {for (final s in states) s['entity_id'] as String: s};
}

/// MeteoSwiss's daily forecast, the date alone: 4° today, −9° tonight.
const _forecast = <Map<String, dynamic>>[
  {'datetime': '2037-12-15', 'condition': 'partlycloudy', 'temperature': 4, 'templow': -6},
  {'datetime': '2037-12-16', 'condition': 'partlycloudy', 'temperature': 3, 'templow': -9},
  {'datetime': '2037-12-17', 'condition': 'cloudy', 'temperature': 2, 'templow': -5},
];

/// Just enough of Home Assistant's websocket for the pages to draw: auth, the
/// states, the forecast subscription; anything else is answered with an
/// empty success.
class _Ha implements HaTransport {
  _Ha(this.states) {
    scheduleMicrotask(() => _emit({'type': 'auth_required', 'ha_version': 'shots'}));
  }

  final Map<String, Map<String, dynamic>> states;
  final _messages = StreamController<String>();

  @override
  Stream<String> get messages => _messages.stream;

  void _emit(Map<String, dynamic> m) => _messages.add(jsonEncode(m));

  void _ok(Object? id, [Object? result]) => _emit({'id': id, 'type': 'result', 'success': true, 'result': result});

  @override
  void send(String data) {
    final msg = (jsonDecode(data) as Map).cast<String, dynamic>();
    final id = msg['id'];
    switch (msg['type']) {
      case 'auth':
        _emit({'type': 'auth_ok', 'ha_version': 'shots'});
      case 'get_states':
        _ok(id, states.values.toList());
      case 'weather/subscribe_forecast':
        _ok(id);
        _emit({
          'id': id,
          'type': 'event',
          'event': {'type': msg['forecast_type'], 'forecast': _forecast},
        });
      default:
        _ok(id);
    }
  }

  @override
  void sendBytes(List<int> data) {}

  @override
  Future<void> close() => _messages.close();
}

// ---- the dashboard -----------------------------------------------------------

const _accueil = <String, dynamic>{
  'type': 'custom:ardoise-accueil-card',
  'weather': 'weather.meteosuisse_lens',
  'temperature': 'sensor.lens_temperature',
  'lights': 'light.toutes_les_lumieres',
  'away': 'input_boolean.appartement_vide',
  'script': 'script.luminosite_generale',
};

const _lumiere = <String, dynamic>{
  'type': 'custom:ardoise-lumiere-card',
  'general': 'light.toutes_les_lumieres',
  'script': 'script.luminosite_generale',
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

const _chauffage = <String, dynamic>{
  'type': 'custom:ardoise-chauffage-card',
  'outside': 'sensor.lens_temperature',
  'away': 'input_boolean.appartement_vide',
  'zones': [
    {'name': 'Séjour', 'climate': 'climate.salon', 'sensor': 'sensor.salon_temperature'},
    {'name': 'Chambre 1', 'climate': 'climate.chambre', 'sensor': 'sensor.chambre_principale_chambre_sud_temperature'},
    {'name': 'Chambre 2', 'climate': 'climate.bureau', 'sensor': 'sensor.chambre_amis_chambre_nord_temperature'},
  ],
};

const _stores = <String, dynamic>{
  'type': 'custom:ardoise-stores-card',
  'covers': [
    {
      'name': 'Chambre 1',
      'entities': ['cover.bedroom'],
    },
    {
      'name': 'Chambre 2',
      'entities': ['cover.office'],
    },
    {
      'name': 'Cuisine',
      'entities': ['cover.kitchen'],
      'travel': 40,
    },
    {
      'name': 'Séjour',
      'entities': ['cover.living_tv', 'cover.living_couch'],
    },
  ],
};

/// The mockup's clock: 08:12 on the day board, 21:47 on the night one.
DateTime _clock({required bool day}) => day ? DateTime(2037, 12, 15, 8, 12) : DateTime(2037, 12, 15, 21, 47);

/// Each page's card, as the registry builds it; Accueil with its clock.
Widget _card(int page, CardConfig c, PanelEnv env, {required bool day}) => switch (page) {
  0 => AccueilCard(config: c, env: env, now: () => _clock(day: day)),
  1 => LumiereCard(config: c, env: env),
  2 => ChauffageCard(config: c, env: env),
  _ => StoresCard(config: c, env: env),
};

// ---- a shot ------------------------------------------------------------------

Future<void> _shot(WidgetTester t, String name, int page, CardConfig config, {required bool day}) async {
  if (_out.isEmpty) return;
  Directory(_out).createSync(recursive: true);
  t.view.physicalSize = const Size(480, 480);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.runAsync(_fonts);

  final house = HaStates();
  final conn = HaConnection(transportFactory: () async => _Ha(_house(day: day)), token: 'shots', states: house);
  final ready = Completer<void>();
  conn.onReady = ready.complete;
  await conn.start();
  await ready.future;
  // not awaited: under fake async the socket's close never completes
  addTearDown(() => unawaited(conn.dispose()));
  final env = PanelEnv(
    states: house,
    conn: conn,
    settings: Settings(url: 'http://shots', token: 'shots'),
  );

  final key = GlobalKey();
  final strings = ValueNotifier(Strings.fr);
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: Ns.theme(),
      builder: (context, child) => L(strings: strings, child: child!),
      home: Scaffold(
        body: RepaintBoundary(
          key: key,
          // nothing moves: the weather icon stays at the start of its loop
          child: TickerMode(
            enabled: false,
            // as the app frames an Ardoise page: its place among the four,
            // then the registry's scope and frame around the card
            child: PageScope(
              index: page,
              shown: ValueNotifier(page),
              awake: ValueNotifier(true),
              child: ArdoisePageInfo(
                index: page,
                count: 4,
                child: ArdoiseScope(
                  states: env.states,
                  child: ArdoiseFrame(child: _card(page, config, env, day: day)),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  // the forecast subscription's answer, and the card's rebuild for it; no
  // time passes, so no timer of the cards fires
  for (var i = 0; i < 4; i++) {
    await t.pump();
  }
  expect(t.takeException(), isNull, reason: name);
  await t.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  const pages = [('accueil', _accueil), ('lumiere', _lumiere), ('chauffage', _chauffage), ('stores', _stores)];
  for (var i = 0; i < pages.length; i++) {
    final (name, config) = pages[i];
    for (final day in [true, false]) {
      final shot = '$name-${day ? 'jour' : 'nuit'}';
      testWidgets(shot, (t) => _shot(t, shot, i, config, day: day));
    }
  }
}
