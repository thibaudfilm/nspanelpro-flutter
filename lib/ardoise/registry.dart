import 'package:flutter/widgets.dart';

import '../cards/env.dart';
import '../config/dashboard.dart';
import 'accueil_card.dart';
import 'chauffage_card.dart';
import 'lumiere_card.dart';
import 'page.dart';
import 'scope.dart';
import 'stores_card.dart';

/// `custom:ardoise-*` -> a whole Ardoise page. Null for any other type, so
/// the main registry can say it does not draw it. Each card arrives here
/// with its own task, as `return _framed(env, XCard(config: c, env: env));`.
Widget? buildArdoiseCard(CardConfig c, PanelEnv env) {
  switch (cardType(c)) {
    case 'ardoise-accueil-card':
      return _framed(env, AccueilCard(config: c, env: env));
    case 'ardoise-lumiere-card':
      return _framed(env, LumiereCard(config: c, env: env));
    case 'ardoise-chauffage-card':
      return _framed(env, ChauffageCard(config: c, env: env));
    case 'ardoise-stores-card':
      return _framed(env, StoresCard(config: c, env: env));
    default:
      return null;
  }
}

/// A card in its page: the day or night palette, the background, the
/// margins and the dots. The cards never wrap themselves.
Widget _framed(PanelEnv env, Widget card) => ArdoiseScope(states: env.states, child: ArdoiseFrame(child: card));
