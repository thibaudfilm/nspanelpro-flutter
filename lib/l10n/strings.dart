import 'package:flutter/widgets.dart';

/// The languages the panel speaks. English is the fallback for everything
/// else Home Assistant might be set to.
enum Lang { en, nl, de, fr }

/// `nl`, `nl-BE`, `de_AT`, `en-GB` -> the language; anything we do not speak
/// -> null, so the caller can fall through to the next source.
Lang? langFromCode(String? code) {
  final c = (code ?? '').trim().toLowerCase();
  if (c.isEmpty) return null;
  final base = c.split(RegExp('[-_]')).first;
  for (final l in Lang.values) {
    if (l.name == base) return l;
  }
  return null;
}

/// Every word the panel draws, in all four languages side by side, so a
/// missing translation is visible in review rather than at the wall.
///
/// Read it with [L.of] inside a build: that also rebuilds the widget when the
/// language changes. Without an [L] above (widget tests), it is English.
class Strings {
  const Strings(this.lang);
  final Lang lang;

  static const en = Strings(Lang.en);
  static const nl = Strings(Lang.nl);
  static const de = Strings(Lang.de);
  static const fr = Strings(Lang.fr);
  static Strings of(Lang l) => switch (l) {
    Lang.en => en,
    Lang.nl => nl,
    Lang.de => de,
    Lang.fr => fr,
  };

  String _t(String en, String nl, String de, String fr) => switch (lang) {
    Lang.en => en,
    Lang.nl => nl,
    Lang.de => de,
    Lang.fr => fr,
  };

  // ---- shared states -------------------------------------------------------

  String get unavailable =>
      _t('Unavailable', 'Niet beschikbaar', 'Nicht verfügbar', 'Indisponible');
  String get unknown => _t('Unknown', 'Onbekend', 'Unbekannt', 'Inconnu');
  String get missing => _t('Missing', 'Ontbreekt', 'Fehlt', 'Manquant');
  String get on => _t('On', 'Aan', 'An', 'Allumé');
  String get off => _t('Off', 'Uit', 'Aus', 'Éteint');
  String get turnOn => _t('Turn on', 'Aanzetten', 'Einschalten', 'Allumer');
  String get turnOff => _t('Turn off', 'Uitzetten', 'Ausschalten', 'Éteindre');
  String get stateOpen => _t('Open', 'Open', 'Offen', 'Ouvert');
  String get stateClosed => _t('Closed', 'Gesloten', 'Geschlossen', 'Fermé');
  String get loading => _t('Loading…', 'Laden…', 'Laden…', 'Chargement…');
  String get connecting => _t('Connecting…', 'Verbinden…', 'Verbinde…', 'Connexion…');
  String get commandFailed =>
      _t('Command failed', 'Opdracht mislukt', 'Befehl fehlgeschlagen', 'Commande échouée');

  /// An entity state HA sends as a raw id (`not_home`, `above_horizon`):
  /// the common ones translated, the rest as they come, made readable.
  String state(String raw) {
    final hit = switch (raw) {
      'on' => on,
      'off' => off,
      'open' => stateOpen,
      'closed' => stateClosed,
      'opening' => coverOpening,
      'closing' => coverClosing,
      'unavailable' => unavailable,
      'unknown' => unknown,
      'home' => _t('Home', 'Thuis', 'Zuhause', 'Présent'),
      'not_home' => _t('Away', 'Afwezig', 'Abwesend', 'Absent'),
      'locked' => _t('Locked', 'Vergrendeld', 'Verriegelt', 'Verrouillé'),
      'unlocked' => _t('Unlocked', 'Ontgrendeld', 'Entriegelt', 'Déverrouillé'),
      'locking' => _t('Locking', 'Vergrendelen', 'Verriegeln', 'Verrouillage'),
      'unlocking' => _t('Unlocking', 'Ontgrendelen', 'Entriegeln', 'Déverrouillage'),
      'jammed' => _t('Jammed', 'Geblokkeerd', 'Blockiert', 'Bloqué'),
      'idle' => _t('Idle', 'Inactief', 'Inaktiv', 'Inactif'),
      'playing' => mediaPlaying,
      'paused' => mediaPaused,
      'standby' => _t('Standby', 'Stand-by', 'Standby', 'Veille'),
      'buffering' => _t('Buffering', 'Bufferen', 'Puffern', 'Mise en mémoire'),
      'cleaning' => _t('Cleaning', 'Schoonmaken', 'Reinigt', 'Nettoyage'),
      'docked' => _t('Docked', 'Gedockt', 'Angedockt', 'À la base'),
      'returning' => _t('Returning', 'Keert terug', 'Kehrt zurück', 'Retour à la base'),
      'charging' => _t('Charging', 'Opladen', 'Lädt', 'En charge'),
      'above_horizon' => _t('Above horizon', 'Boven de horizon', 'Über dem Horizont', 'Au-dessus de l’horizon'),
      'below_horizon' => _t('Below horizon', 'Onder de horizon', 'Unter dem Horizont', 'Sous l’horizon'),
      _ => null,
    };
    if (hit != null) return hit;
    return raw.isEmpty
        ? raw
        : raw[0].toUpperCase() + raw.substring(1).replaceAll('_', ' ');
  }

  // ---- dates ---------------------------------------------------------------

  /// Monday = 0, as `DateTime.weekday - 1`.
  List<String> get daysShort => switch (lang) {
    Lang.en => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    Lang.nl => const ['ma', 'di', 'wo', 'do', 'vr', 'za', 'zo'],
    Lang.de => const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'],
    Lang.fr => const ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'],
  };
  List<String> get daysLong => switch (lang) {
    Lang.en => const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'],
    Lang.nl => const ['maandag', 'dinsdag', 'woensdag', 'donderdag', 'vrijdag', 'zaterdag', 'zondag'],
    Lang.de => const ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'],
    Lang.fr => const ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'],
  };
  List<String> get months => switch (lang) {
    Lang.en => const [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ],
    Lang.nl => const [
      'januari', 'februari', 'maart', 'april', 'mei', 'juni',
      'juli', 'augustus', 'september', 'oktober', 'november', 'december',
    ],
    Lang.de => const [
      'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni',
      'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember',
    ],
    Lang.fr => const [
      'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
      'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
    ],
  };

  /// `shortDate`'s month: the first three letters for en, nl, de; French
  /// has its own abbreviations (`févr.`, `juil.`), which no `substring` gives.
  static const _monthsShortFr = [
    'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
    'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
  ];

  String dayShort(DateTime d) => daysShort[d.weekday - 1];

  /// The clock's date line: `Monday 13 November`, `maandag 13 november`,
  /// `Montag, 13. November`, `lundi 13 novembre` (`lundi 1er novembre`).
  String longDate(DateTime d) {
    final day = daysLong[d.weekday - 1], month = months[d.month - 1];
    return switch (lang) {
      Lang.en || Lang.nl => '$day ${d.day} $month',
      Lang.de => '$day, ${d.day}. $month',
      Lang.fr => '$day ${d.day == 1 ? '1er' : d.day} $month',
    };
  }

  // ---- light ---------------------------------------------------------------

  String get lightLow => _t('Low', 'Laag', 'Niedrig', 'Faible');
  String get lightMid => _t('Mid', 'Half', 'Mittel', 'Moyen');
  String get lightFull => _t('Full', 'Vol', 'Voll', 'Fort');

  // ---- cover ---------------------------------------------------------------

  String get coverOpening => _t('Opening', 'Gaat open', 'Öffnet', 'Ouverture');
  String get coverClosing => _t('Closing', 'Gaat dicht', 'Schließt', 'Fermeture');
  String coverPercentOpen(int pct) =>
      _t('$pct% open', '$pct% open', '$pct% offen', 'Ouvert à $pct\u00a0%');
  String get coverOpen => _t('Open', 'Openen', 'Öffnen', 'Ouvrir');
  String get coverStop => _t('Stop', 'Stop', 'Stopp', 'Stop');
  String get coverClose => _t('Close', 'Sluiten', 'Schließen', 'Fermer');
  String get coverPresetOpen => _t('Open', 'Open', 'Offen', 'Ouvert');
  String get coverPresetHalf => _t('Half', 'Half', 'Halb', 'Mi-hauteur');
  String get coverPresetShut => _t('Shut', 'Dicht', 'Zu', 'Fermé');

  // ---- climate -------------------------------------------------------------

  String? hvacMode(String mode) => switch (mode) {
    'off' => off,
    'heat' => _t('Heat', 'Verwarmen', 'Heizen', 'Chauffage'),
    'cool' => _t('Cool', 'Koelen', 'Kühlen', 'Froid'),
    'heat_cool' || 'auto' => _t('Auto', 'Auto', 'Auto', 'Auto'),
    'dry' => _t('Dry', 'Drogen', 'Trocknen', 'Déshum.'),
    'fan_only' => _t('Fan', 'Ventilator', 'Lüfter', 'Ventilo'),
    _ => null,
  };

  /// What the thermostat is doing right now (`hvac_action`).
  String hvacAction(String action) => switch (action) {
    'heating' => _t('Heating', 'Verwarmt', 'Heizt', 'Chauffe'),
    'cooling' => _t('Cooling', 'Koelt', 'Kühlt', 'Refroidit'),
    'drying' => _t('Drying', 'Droogt', 'Trocknet', 'Déshumidifie'),
    'fan' => _t('Fan', 'Ventileert', 'Lüftet', 'Ventile'),
    'idle' => _t('Idle', 'Inactief', 'Leerlauf', 'Au repos'),
    'off' => off,
    'preheating' => _t('Preheating', 'Voorverwarmen', 'Vorheizen', 'Préchauffage'),
    'defrosting' => _t('Defrosting', 'Ontdooien', 'Abtauen', 'Dégivrage'),
    _ => state(action),
  };
  String climateNow(String temp) => _t('Now $temp°', 'Nu $temp°', 'Jetzt $temp°', 'Actuel $temp°');
  String get climateEco => _t('Eco', 'Eco', 'Eco', 'Éco');
  String get climateDay => _t('Day', 'Dag', 'Tag', 'Jour');
  String get climateWarm => _t('Warm', 'Warm', 'Warm', 'Chaud');

  // ---- media ---------------------------------------------------------------

  String get mediaNothing => _t('Nothing playing', 'Er speelt niets', 'Keine Wiedergabe', 'Aucune lecture');
  String get mediaPaused => _t('Paused', 'Gepauzeerd', 'Pausiert', 'En pause');
  String get mediaPlaying => _t('Playing', 'Speelt af', 'Wiedergabe', 'Lecture');
  String get mediaPrevious => _t('Previous', 'Vorige', 'Zurück', 'Précédent');
  String get mediaPause => _t('Pause', 'Pauze', 'Pause', 'Pause');
  String get mediaPlay => _t('Play', 'Afspelen', 'Abspielen', 'Lecture');
  String get mediaNext => _t('Next', 'Volgende', 'Weiter', 'Suivant');
  String get mediaStop => _t('Stop', 'Stop', 'Stopp', 'Stop');

  // ---- status --------------------------------------------------------------

  String get detected => _t('Detected', 'Gedetecteerd', 'Erkannt', 'Détecté');
  String get clear => _t('Clear', 'Vrij', 'Frei', 'Libre');
  String get wet => _t('Wet', 'Nat', 'Nass', 'Humide');
  String get dry => _t('Dry', 'Droog', 'Trocken', 'Sec');
  String get problem => _t('Problem', 'Probleem', 'Problem', 'Problème');
  String get ok => _t('OK', 'OK', 'OK', 'OK');
  String get allClear => _t('All clear', 'Alles in orde', 'Alles in Ordnung', 'Tout est en ordre');

  // ---- calendar ------------------------------------------------------------

  String get calToday => _t('Today', 'Vandaag', 'Heute', 'Aujourd’hui');
  String get calTomorrow => _t('Tomorrow', 'Morgen', 'Morgen', 'Demain');
  String get calAllDay => _t('All day', 'Hele dag', 'Ganztägig', 'Toute la journée');
  String calUntil(String time) => _t('until $time', 'tot $time', 'bis $time', 'jusqu’à $time');
  String get calNothing => _t('Nothing coming up', 'Niets gepland', 'Keine Termine', 'Rien de prévu');

  /// A day in the calendar card's date column: `Wed 10 Dec`, `wo 10 dec`,
  /// `Mi, 10. Dez`, `mer. 10 déc.` - the same words as the web card.
  String shortDate(DateTime d) {
    final month = lang == Lang.fr
        ? _monthsShortFr[d.month - 1]
        : months[d.month - 1].substring(0, 3);
    return switch (lang) {
      Lang.en || Lang.nl || Lang.fr => '${dayShort(d)} ${d.day} $month',
      Lang.de => '${dayShort(d)}, ${d.day}. $month',
    };
  }

  // ---- buttons, camera -----------------------------------------------------

  String get tapAgain => _t('Tap again', 'Tik nogmaals', 'Erneut tippen', 'Touchez encore');
  String get run => _t('Run', 'Uitvoeren', 'Ausführen', 'Lancer');
  String get cameraUnavailable =>
      _t('Camera unavailable', 'Camera niet beschikbaar', 'Kamera nicht verfügbar', 'Caméra indisponible');
  String get noPicture => _t('No picture', 'Geen beeld', 'Kein Bild', 'Pas d’image');

  // ---- alarm ---------------------------------------------------------------

  String alarmMode(String key) => switch (key) {
    'home' => _t('Home', 'Thuis', 'Zuhause', 'Maison'),
    'away' => _t('Away', 'Afwezig', 'Abwesend', 'Absent'),
    'night' => _t('Night', 'Nacht', 'Nacht', 'Nuit'),
    'custom_bypass' => _t('Bypass', 'Overbruggen', 'Überbrücken', 'Contournement'),
    'vacation' => _t('Vacation', 'Vakantie', 'Urlaub', 'Vacances'),
    _ => state(key),
  };

  /// The keypad title for arming in a mode: `Arm away`, `Afwezig
  /// inschakelen`, `Abwesend aktivieren`, `Activer : absent`.
  String armIn(String key) {
    final m = alarmMode(key);
    return _t('Arm ${m.toLowerCase()}', '$m inschakelen', '$m aktivieren', 'Activer\u00a0: ${m.toLowerCase()}');
  }

  String get disarm => _t('Disarm', 'Uitschakelen', 'Deaktivieren', 'Désactiver');
  String get disarmed => _t('Disarmed', 'Uitgeschakeld', 'Deaktiviert', 'Désactivée');
  String get armedHome => _t('Armed home', 'Ingeschakeld thuis', 'Aktiviert zuhause', 'Activée\u00a0: maison');
  String get armedAway => _t('Armed away', 'Ingeschakeld afwezig', 'Aktiviert abwesend', 'Activée\u00a0: absent');
  String get armedNight => _t('Armed night', 'Ingeschakeld nacht', 'Aktiviert Nacht', 'Activée\u00a0: nuit');
  String get armedVacation =>
      _t('Armed vacation', 'Ingeschakeld vakantie', 'Aktiviert Urlaub', 'Activée\u00a0: vacances');
  String get armedBypass =>
      _t('Armed (bypass)', 'Ingeschakeld (overbrugd)', 'Aktiviert (überbrückt)', 'Activée (contournement)');
  String get arming => _t('Arming…', 'Inschakelen…', 'Aktiviere…', 'Activation…');
  String get disarming => _t('Disarming…', 'Uitschakelen…', 'Deaktiviere…', 'Désactivation…');
  String get pending => _t('Pending…', 'In afwachting…', 'Ausstehend…', 'En attente…');
  String get triggered => _t('TRIGGERED', 'ALARM', 'ALARM', 'ALARME');
  String changedBy(String who) => _t('by $who', 'door $who', 'von $who', 'par $who');
  String get enterCode => _t('Enter the code', 'Voer de code in', 'Code eingeben', 'Entrez le code');
  String get wrongCode => _t('Wrong code', 'Verkeerde code', 'Falscher Code', 'Code erroné');

  // ---- weather -------------------------------------------------------------

  /// HA's condition ids in a sentence. Anything not listed reads fine with
  /// its dashes turned into spaces.
  String condition(String id) => switch (id) {
    'clear-night' => _t('Clear', 'Helder', 'Klar', 'Dégagé'),
    'cloudy' => _t('Cloudy', 'Bewolkt', 'Bewölkt', 'Couvert'),
    'exceptional' => _t('Severe', 'Extreem weer', 'Unwetter', 'Temps violent'),
    'fog' => _t('Fog', 'Mist', 'Nebel', 'Brouillard'),
    'hail' => _t('Hail', 'Hagel', 'Hagel', 'Grêle'),
    'lightning' => _t('Lightning', 'Onweer', 'Gewitter', 'Orage'),
    'lightning-rainy' => _t('Thunder, rain', 'Onweer, regen', 'Gewitter, Regen', 'Orage, pluie'),
    'partlycloudy' => _t('Partly cloudy', 'Half bewolkt', 'Teilweise bewölkt', 'Éclaircies'),
    'pouring' => _t('Heavy rain', 'Stortregen', 'Starkregen', 'Forte pluie'),
    'rainy' => _t('Rainy', 'Regen', 'Regen', 'Pluie'),
    'snowy' => _t('Snowy', 'Sneeuw', 'Schnee', 'Neige'),
    'snowy-rainy' => _t('Sleet', 'Natte sneeuw', 'Schneeregen', 'Neige fondue'),
    'sunny' => _t('Sunny', 'Zonnig', 'Sonnig', 'Ensoleillé'),
    'windy' || 'windy-variant' => _t('Windy', 'Winderig', 'Windig', 'Venteux'),
    _ => state(id.replaceAll('-', ' ')),
  };
  String get night => _t('Night', 'Nacht', 'Nacht', 'Nuit');

  /// The screensaver's rain line: `80% · 1.2mm rain`.
  String rainLine(String rain) => _t('$rain rain', '$rain regen', '$rain Regen', '$rain de pluie');

  // ---- dashboard messages --------------------------------------------------

  String get tokenRejected => _t(
    'That token was rejected. Paste a new one.',
    'Dat token is geweigerd. Plak een nieuw token.',
    'Dieser Token wurde abgelehnt. Füge einen neuen ein.',
    'Ce jeton a été refusé. Collez-en un nouveau.',
  );
  String noCards(String dashboard) => _t(
    'The dashboard "$dashboard" has no cards this app can draw. It needs custom:nspanel-* cards.',
    'Het dashboard "$dashboard" heeft geen kaarten die deze app kan tekenen. Het heeft custom:nspanel-* kaarten nodig.',
    'Das Dashboard "$dashboard" hat keine Karten, die diese App zeichnen kann. Es braucht custom:nspanel-* Karten.',
    'Le tableau de bord «\u00a0$dashboard\u00a0» n’a aucune carte que cette appli sait afficher. Il lui faut des cartes custom:nspanel-*.',
  );
  String get defaultDashboardShort => _t('default', 'standaard', 'Standard', 'par défaut');
  String get theDefaultDashboard =>
      _t('the default dashboard', 'het standaarddashboard', 'das Standard-Dashboard', 'le tableau de bord par défaut');
  String couldNotLoad(String name, Object e) => _t(
    'Could not load $name: $e',
    'Kon $name niet laden: $e',
    '$name konnte nicht geladen werden: $e',
    'Impossible de charger $name\u00a0: $e',
  );
  String notTakenOver(String path) => _t(
    'Dashboard "$path" exists but has no saved config yet - it is still the '
        'auto-generated one. In Home Assistant open it, then ⋮ → Edit dashboard → '
        'Take control, add the nspanel cards and save. This panel reloads on its own.',
    'Dashboard "$path" bestaat, maar heeft nog geen opgeslagen configuratie - het is '
        'nog het automatisch gegenereerde. Open het in Home Assistant, dan ⋮ → Dashboard '
        'bewerken → Overnemen, voeg de nspanel-kaarten toe en sla op. Dit paneel laadt '
        'vanzelf opnieuw.',
    'Das Dashboard "$path" existiert, hat aber noch keine gespeicherte Konfiguration - '
        'es ist noch das automatisch erzeugte. Öffne es in Home Assistant, dann ⋮ → '
        'Dashboard bearbeiten → Kontrolle übernehmen, füge die nspanel-Karten hinzu und '
        'speichere. Dieses Panel lädt von selbst neu.',
    'Le tableau de bord «\u00a0$path\u00a0» existe, mais n’a pas encore de configuration '
        'enregistrée\u00a0: c’est encore celui généré automatiquement. Dans Home Assistant, '
        'ouvrez-le, puis ⋮ → Modifier le tableau de bord → Prendre le contrôle, ajoutez '
        'les cartes nspanel et enregistrez. Ce panneau se recharge tout seul.',
  );
  String get emptyForDefault => _t(
    '(empty) for the default dashboard',
    '(leeg) voor het standaarddashboard',
    '(leer) für das Standard-Dashboard',
    '(vide) pour le tableau de bord par défaut',
  );
  String get dashboardsHere => _t(
    'Dashboards on this Home Assistant:',
    'Dashboards in deze Home Assistant:',
    'Dashboards in diesem Home Assistant:',
    'Tableaux de bord de ce Home Assistant\u00a0:',
  );
  String get howToChange => _t(
    'Hold two fingers on the screen to change it.',
    'Houd twee vingers op het scherm om dit te wijzigen.',
    'Halte zwei Finger auf den Bildschirm, um das zu ändern.',
    'Maintenez deux doigts sur l’écran pour le modifier.',
  );

  // ---- setup screen --------------------------------------------------------

  String get setupTitle =>
      _t('Connect to Home Assistant', 'Verbinden met Home Assistant', 'Mit Home Assistant verbinden', 'Connexion à Home Assistant');
  String get setupIntro => _t(
    'Create a long-lived access token under your profile, Security, at the '
        'bottom. It is stored on this panel only.',
    'Maak onderaan je profiel, onder Beveiliging, een langlevend toegangstoken aan. '
        'Het wordt alleen op dit paneel bewaard.',
    'Erstelle unten in deinem Profil unter Sicherheit einen langlebigen '
        'Zugangstoken. Er wird nur auf diesem Panel gespeichert.',
    'Créez un jeton d’accès de longue durée en bas de votre profil, sous '
        'Sécurité. Il n’est enregistré que sur ce panneau.',
  );
  String get setupBothNeeded => _t(
    'Both the URL and a token are needed.',
    'Zowel de URL als een token is nodig.',
    'Sowohl die URL als auch ein Token werden benötigt.',
    'L’URL et un jeton sont tous deux nécessaires.',
  );
  String get setupUrl => _t('Home Assistant URL', 'Home Assistant-URL', 'Home Assistant-URL', 'URL de Home Assistant');
  String get setupToken =>
      _t('Long-lived access token', 'Langlevend toegangstoken', 'Langlebiger Zugangstoken', 'Jeton d’accès de longue durée');
  String get setupNewToken => _t(
    'New token (leave empty to keep the current one)',
    'Nieuw token (leeg laten om het huidige te houden)',
    'Neuer Token (leer lassen, um den aktuellen zu behalten)',
    'Nouveau jeton (laisser vide pour garder l’actuel)',
  );
  String get setupDashboard => _t(
    'Dashboard (url path, empty = default)',
    'Dashboard (url-pad, leeg = standaard)',
    'Dashboard (URL-Pfad, leer = Standard)',
    'Tableau de bord (chemin URL, vide = par défaut)',
  );
  String get setupExample => _t('e.g.', 'bijv.', 'z. B.', 'p. ex.');
  String get setupDeviceName => _t(
    'Device name in Home Assistant',
    'Apparaatnaam in Home Assistant',
    'Gerätename in Home Assistant',
    'Nom de l’appareil dans Home Assistant',
  );
  String get setupMqtt => _t(
    'MQTT broker (host or host:port, empty = no device)',
    'MQTT-broker (host of host:poort, leeg = geen apparaat)',
    'MQTT-Broker (Host oder Host:Port, leer = kein Gerät)',
    'Broker MQTT (hôte ou hôte:port, vide = pas d’appareil)',
  );
  String get setupMqttUser => _t('MQTT user', 'MQTT-gebruiker', 'MQTT-Benutzer', 'Utilisateur MQTT');
  String get setupMqttPass => _t('MQTT password', 'MQTT-wachtwoord', 'MQTT-Passwort', 'Mot de passe MQTT');
  String get setupPassKept =>
      _t('password (kept)', 'wachtwoord (bewaard)', 'Passwort (beibehalten)', 'mot de passe (conservé)');
  String setupTextSize(int min, int max) => _t(
    'Text size in % ($min-$max)',
    'Tekstgrootte in % ($min-$max)',
    'Textgröße in % ($min-$max)',
    'Taille du texte en\u00a0% ($min-$max)',
  );
  String get setupConnect => _t('Connect', 'Verbinden', 'Verbinden', 'Connecter');
  String get setupNoProximity => _t(
    'No proximity sensor on this device.',
    'Geen nabijheidssensor op dit apparaat.',
    'Kein Näherungssensor auf diesem Gerät.',
    'Aucun capteur de proximité sur cet appareil.',
  );
  String setupProximityNow(String v) => _t(
    'Proximity sensor now: $v',
    'Nabijheidssensor nu: $v',
    'Näherungssensor jetzt: $v',
    'Capteur de proximité\u00a0: $v',
  );
  String get setupApp => _t('App', 'App', 'App', 'Appli');
  String setupUpdateTo(String v) => _t('Update to $v', 'Bijwerken naar $v', 'Auf $v aktualisieren', 'Passer à $v');
  String get setupCheckUpdates =>
      _t('Check for updates', 'Zoeken naar updates', 'Nach Updates suchen', 'Chercher des mises à jour');

  // ---- voice ---------------------------------------------------------------

  String get voiceListening => _t('Listening', 'Luisteren', 'Zuhören', 'J’écoute');
  String get voiceListeningHint =>
      _t('I am all ears…', 'Ik luister…', 'Ich höre zu…', 'Je vous écoute…');
  String get voiceThinking => _t('Thinking', 'Denken', 'Denken', 'Je réfléchis');
  String get voiceThinkingHint =>
      _t('Working on it…', 'Even nadenken…', 'Einen Moment…', 'Un instant…');
  String get voiceResponding => _t('Responding', 'Antwoorden', 'Antworten', 'Je réponds');
  String get voiceRespondingHint => _t('Speaking…', 'Aan het woord…', 'Spricht…', 'Je parle…');
  String get voiceDone => _t('Done', 'Klaar', 'Fertig', 'Terminé');
  String get voiceDoneHint =>
      _t('Tap to close', 'Tik om te sluiten', 'Zum Schließen tippen', 'Touchez pour fermer');
  String get voiceFailed => _t(
    'That did not work',
    'Dat lukte niet',
    'Das hat nicht geklappt',
    'Ça n’a pas marché',
  );
  String get voiceFailedHint =>
      _t('Try again', 'Probeer het opnieuw', 'Versuch es noch einmal', 'Réessayez');
  String get voiceClose => _t('Close', 'Sluiten', 'Schließen', 'Fermer');

  // ---- ardoise -------------------------------------------------------------

  String get goodnight => _t('Goodnight', 'Welterusten', 'Gute Nacht', 'Bonne nuit');
  String get lightsAt30 =>
      _t('Lights at 30%', 'Lampen op 30%', 'Lichter auf 30\u00a0%', 'Lumières à 30\u00a0%');
  String get nothingOn =>
      _t('Nothing on', 'Niets aan', 'Nichts an', 'Rien d’allumé');
  String get leave => _t('Leaving', 'Ik ga weg', 'Ich gehe', 'Je pars');
  String get leaveConfirm => _t(
    'Tap again to leave',
    'Tik nogmaals om te vertrekken',
    'Zum Gehen erneut tippen',
    'Touchez encore pour partir',
  );
  String get comeBack => _t('I am back', 'Ik ben thuis', 'Ich bin zurück', 'Je rentre');
  String get awayMode => _t('Away mode', 'Afwezig-modus', 'Abwesenheitsmodus', 'Mode absent');
  String get lightTitle => _t('Light', 'Licht', 'Licht', 'Lumière');
  String get general => _t('General', 'Algemeen', 'Allgemein', 'Général');
  String get lightOff => _t('Off', 'Uit', 'Aus', 'Éteint');
  String get lightOn => _t('On', 'Aan', 'An', 'Allumé');
  String get heatingTitle => _t('Heating', 'Verwarming', 'Heizung', 'Chauffage');
  String get outside => _t('Outside', 'Buiten', 'Draußen', 'Dehors');
  String get inside => _t('Inside', 'Binnen', 'Drinnen', 'Dedans');
  String get current => _t('Current', 'Huidig', 'Aktuell', 'Actuel');
  String get heatingOff => _t('Off', 'Uit', 'Aus', 'Arrêt');
  String get blindsTitle => _t('Blinds', 'Rolluiken', 'Rollläden', 'Stores');
  String get blindOpen => _t('Open', 'Open', 'Offen', 'Ouvert');
  String get blindClosed => _t('Closed', 'Dicht', 'Geschlossen', 'Fermé');
  String blindOpenAt(String pct) =>
      _t('Open at $pct', 'Open op $pct', 'Offen auf $pct', 'Ouvert à $pct');
  String get blindOpening => _t('Opening…', 'Gaat open…', 'Öffnet…', 'S’ouvre…');
  String get blindClosing => _t('Closing…', 'Gaat dicht…', 'Schließt…', 'Se ferme…');
  String upTo(String deg) => _t('up to $deg', 'tot $deg', 'bis $deg', 'jusqu’à $deg');
  String tonight(String deg) =>
      _t('$deg tonight', '$deg vannacht', '$deg heute Nacht', '$deg cette nuit');
}

/// The panel's language, for every widget under it. Sits above the navigator
/// and the screensaver overlay, so sheets and the saver clock follow too.
class L extends InheritedNotifier<ValueNotifier<Strings>> {
  const L({super.key, required ValueNotifier<Strings> strings, required super.child})
    : super(notifier: strings);

  /// The strings, and a rebuild of the caller when the language changes.
  static Strings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<L>()?.notifier?.value ??
      Strings.en;
}
