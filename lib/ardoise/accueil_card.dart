import 'dart:async';

import 'package:flutter/widgets.dart';

import '../cards/env.dart';
import '../cards/forecast_feed.dart';
import '../config/dashboard.dart';
import '../ha/states.dart';
import '../l10n/strings.dart';
import '../ui/page_scope.dart';
import 'format.dart';
import 'palette.dart';
import 'scope.dart';
import 'weather_icons.dart';

// ---- the forecast ------------------------------------------------------------
//
// A daily slot is matched to a day by the calendar date written at the start
// of its `datetime`, never by parsing it and converting zones: MeteoSwiss sends
// the date alone (`2026-12-21`), other providers local midnight with its zone
// (`2026-12-15T00:00:00+01:00`), and in UTC - where CI runs - that midnight is
// still the day before. Both name the day they mean in their first ten
// characters.

/// The day's high: the `temperature` of [now]'s day, null when the forecast
/// has no such day or no number for it.
num? dayHigh(List<dynamic> forecast, DateTime now) =>
    _number(_slot(forecast, now)?['temperature']);

/// The coming night's low: from noon on, the `templow` of the day after
/// [now] (the next morning's); before noon, the `templow` of [now]'s day
/// (this morning's, the night still going on).
num? nightLow(List<dynamic> forecast, DateTime now) {
  final n = now.toLocal();
  final day = n.hour >= 12 ? DateTime(n.year, n.month, n.day + 1) : n;
  return _number(_slot(forecast, day)?['templow']);
}

/// The line under the outside temperature: the condition, then the day's
/// high while the sun is up ([day]), or the coming night's low once it is
/// down. Just the condition when the forecast does not have that number.
/// `Éclaircies, jusqu’à 4°`, `Neige, −9° cette nuit`.
String weatherSummary(
  Strings t, {
  required String condition,
  required List<dynamic> forecast,
  required bool day,
  required DateTime now,
}) {
  final label = t.condition(condition);
  final v = day ? dayHigh(forecast, now) : nightLow(forecast, now);
  if (v == null) return label;
  return '$label, ${day ? t.upTo(degrees(v)) : t.tonight(degrees(v))}';
}

Map<dynamic, dynamic>? _slot(List<dynamic> forecast, DateTime day) {
  final d = day.toLocal();
  final key = '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
  for (final f in forecast) {
    if (f is! Map) continue;
    final at = f['datetime']?.toString() ?? '';
    if (at.length >= 10 && at.substring(0, 10) == key) return f;
  }
  return null;
}

String _two(int n) => n.toString().padLeft(2, '0');

num? _number(Object? v) => switch (v) {
  final num n when n.isFinite => n,
  final String s => num.tryParse(s),
  _ => null,
};

// ---- the card ----------------------------------------------------------------

/// The Ardoise home page, the one the tenant sees first: the date, the time,
/// the outside temperature from the house's own sensor, MeteoSwiss's animated
/// icon with a one-line summary, and two buttons, « Bonne nuit » and « Je pars »
/// (« Je rentre » while the flat is empty).
///
/// Config: `weather` (the MeteoSwiss entity; its daily forecast comes from
/// [ForecastFeed]), `temperature` (a numeric sensor), `lights` (on when any
/// lamp is), `away` (an `input_boolean`), `script` (called with `niveau: 77`,
/// 30 % of 255), and `animate`: `always`, the default, or `touch` - the
/// fallback if the icon turns out to cost frames - which plays it only for
/// the 10 s after a touch or a change of condition. Either way it is still
/// whenever the page is not on screen.
///
/// Commands go when the finger lifts. A missing entity says « Indisponible »
/// where its value goes; an unavailable MeteoSwiss hides the icon and the
/// summary and leaves the sensor's temperature. Bonne nuit needs both
/// `script` and a `lights` HA can read: without them it cannot tell whether
/// anything is on, and says « Indisponible » too. A Bonne nuit HA refuses
/// goes back to « Bonne nuit » at once.
class AccueilCard extends StatefulWidget {
  const AccueilCard({super.key, required this.config, required this.env, this.now = DateTime.now});
  final CardConfig config;
  final PanelEnv env;

  /// The clock, read once a minute; a test hands in its own.
  final DateTime Function() now;

  @override
  State<AccueilCard> createState() => _AccueilCardState();
}

enum _Night { ready, dimmed, nothingOn }

class _AccueilCardState extends State<AccueilCard> with ForecastFeed<AccueilCard> {
  /// How long « Lumières à 30 % » or « Rien d’allumé » stays up.
  static const _feedback = Duration(milliseconds: 2500);

  /// How long « Touchez encore pour partir » waits for the second touch.
  static const _confirm = Duration(seconds: 4);

  /// With `animate: touch`, how long the icon plays after a touch.
  static const _touchPlay = Duration(seconds: 10);

  /// The script's level for Bonne nuit: 30 % of 255.
  static const _niveau = 77;

  /// The mockup's 30 px margin, less the 24 the frame already keeps; at the
  /// bottom, 40 px from the edge, where the mockup's buttons end above the
  /// dots.
  static const _inset = EdgeInsets.fromLTRB(6, 6, 6, 12);

  CardConfig get c => widget.config;
  String _id(String key) => c.str(key) ?? '';
  HaState? _state(String key) => widget.env.states.get(_id(key));
  bool get _onTouch => c.str('animate') == 'touch';

  @override
  PanelEnv get forecastEnv => widget.env;
  @override
  CardConfig get forecastConfig => {'entity': c['weather'], 'forecast_type': 'daily', 'forecast_count': 3};

  late DateTime _now;
  Timer? _minute, _nightDone, _disarm, _still;
  _Night _night = _Night.ready;
  bool _armed = false;
  bool _playing = false;
  String? _condition;

  /// `away`'s state when last seen, to tell when it changes.
  String? _away;

  Listenable? _house;
  PageScope? _scope;
  Listenable? _scopeChanges;

  @override
  void initState() {
    super.initState();
    _now = widget.now();
    _nextMinute(_now);
    _condition = _state('weather')?.state;
    _away = _state('away')?.state;
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _followScope();
  }

  @override
  void didUpdateWidget(AccueilCard old) {
    super.didUpdateWidget(old);
    _followScope();
    if (!_sameEntities(old.config, c)) {
      _house?.removeListener(_onHouse);
      _listen();
    }
  }

  @override
  void dispose() {
    for (final t in [_minute, _nightDone, _disarm, _still]) {
      t?.cancel();
    }
    _house?.removeListener(_onHouse);
    _scopeChanges?.removeListener(_onScope);
    super.dispose();
  }

  // ---- what it follows --------------------------------------------------------

  static const _entities = ['weather', 'temperature', 'lights', 'away'];

  bool _sameEntities(CardConfig a, CardConfig b) => _entities.every((k) => a[k] == b[k]);

  void _listen() {
    final states = widget.env.states;
    _house = Listenable.merge([
      for (final k in _entities) states.listen(_id(k)),
      states.listen('sun.sun'),
    ])..addListener(_onHouse);
  }

  void _onHouse() {
    if (!mounted) return;
    final condition = _state('weather')?.state;
    if (condition != _condition) {
      // a new sky is worth showing once, even when the icon only plays on a touch
      if (_condition != null && _onTouch) _play();
      _condition = condition;
    }
    final away = _state('away')?.state;
    if (away != _away) {
      // emptied or lived in again, here or from a phone: a « Je pars » half
      // done is over, or « Je rentre » could come back as its confirmation
      _away = away;
      _disarm?.cancel();
      _armed = false;
    }
    setState(() {});
  }

  /// The pager says whether this page is on screen; the camera card follows
  /// it the same way.
  void _followScope() {
    final scope = PageScope.maybeOf(context);
    if (identical(scope, _scope)) return;
    _scopeChanges?.removeListener(_onScope);
    _scope = scope;
    _scopeChanges = scope?.changes;
    _scopeChanges?.addListener(_onScope);
  }

  void _onScope() {
    if (mounted) setState(() {});
  }

  bool get _animate => (_scope?.active ?? true) && (!_onTouch || _playing);

  // ---- the clock --------------------------------------------------------------

  /// One timer to the next minute, then the clock is read again: a clock that
  /// jumped (a test, the panel waking) puts itself right on the next tick.
  void _nextMinute(DateTime from) {
    var wait = DateTime(from.year, from.month, from.day, from.hour, from.minute + 1).difference(from);
    // a DST change makes that local minute odd; the seconds left are not
    if (wait <= Duration.zero || wait > const Duration(minutes: 1)) {
      wait = Duration(seconds: 60 - from.second);
    }
    _minute = Timer(wait, () {
      if (!mounted) return;
      final now = widget.now();
      setState(() => _now = now);
      _nextMinute(now);
    });
  }

  // ---- touches ----------------------------------------------------------------

  void _touched(PointerDownEvent _) {
    if (_onTouch) _play();
  }

  void _play() {
    _still?.cancel();
    _still = Timer(_touchPlay, () {
      if (mounted) setState(() => _playing = false);
    });
    if (!_playing) setState(() => _playing = true);
  }

  void _goodnight() {
    final on = _state('lights')?.isOn ?? false;
    _nightDone?.cancel();
    final done = _nightDone = Timer(_feedback, () {
      if (mounted) setState(() => _night = _Night.ready);
    });
    if (on) {
      unawaited(
        widget.env.conn.callService('script', 'turn_on', {
          'entity_id': _id('script'),
          'variables': {'niveau': _niveau},
        }).then((ok) {
          // refused: the lights are not at 30 % - unless touched again since
          if (ok || !mounted || !identical(_nightDone, done)) return;
          done.cancel();
          setState(() => _night = _Night.ready);
        }),
      );
    }
    setState(() => _night = on ? _Night.dimmed : _Night.nothingOn);
  }

  void _leave() {
    if (!_armed) {
      _disarm?.cancel();
      _disarm = Timer(_confirm, () {
        if (mounted) setState(() => _armed = false);
      });
      setState(() => _armed = true);
      return;
    }
    _disarm?.cancel();
    setState(() => _armed = false);
    unawaited(widget.env.conn.callService('input_boolean', 'turn_on', {'entity_id': _id('away')}));
  }

  void _comeBack() {
    unawaited(widget.env.conn.callService('input_boolean', 'turn_off', {'entity_id': _id('away')}));
  }

  // ---- the page ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final p = ArdoiseScope.of(context);
    final t = L.of(context);

    final sky = _state('weather');
    final glyph = sky == null ? null : weatherGlyph(sky.state);
    final day = isDay(widget.env.states.get('sun.sun'));
    final reading = _state('temperature')?.numeric;
    final outside = reading != null && reading.isFinite ? reading : null;
    final vide = _state('away');
    final away = vide?.state == 'on';
    final knownAway = vide != null && !vide.isBroken;
    final armed = _armed && knownAway && !away;
    final group = _state('lights');
    // without the group's state, « Rien d’allumé » could be a lie
    final canDim = _id('script').isNotEmpty && group != null && !group.isBroken;

    final date = Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(
            dateLine(t, _now),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            // the mockup's 500: Albert Sans is bundled at 400 and 600, and
            // 500 falls back to 400 as CSS would have it
            style: ardoiseText(size: 20, color: p.muted),
          ),
        ),
        if (away) ...[
          const SizedBox(width: 12),
          Text(t.awayMode, maxLines: 1, style: ardoiseText(size: 16, weight: FontWeight.w600, color: p.amberText)),
        ],
      ],
    );

    // On a line of its own, nothing beside it: its proportional figures
    // (Albert Sans has no tabular ones) change its width and move nothing.
    final clock = Text(
      clockText(_now),
      maxLines: 1,
      softWrap: false,
      style: ardoiseText(size: 124, weight: FontWeight.w200, color: p.text).copyWith(height: 1, letterSpacing: -4),
    );

    final weather = SizedBox(
      height: 88,
      child: Row(
        children: [
          if (glyph != null) ...[
            AnimatedWeatherIcon(glyph: glyph, night: !day, animate: _animate, size: 88),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (outside != null)
                  Text(
                    degrees(outside),
                    maxLines: 1,
                    softWrap: false,
                    style: ardoiseText(size: 46, color: p.text).copyWith(height: 1),
                  )
                else
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      t.unavailable,
                      maxLines: 1,
                      softWrap: false,
                      style: ardoiseText(size: 46, color: p.muted).copyWith(height: 1),
                    ),
                  ),
                if (glyph != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    weatherSummary(t, condition: sky!.state, forecast: forecastList(sky), day: day, now: _now),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: ardoiseText(size: 18, color: p.muted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    final goodnight = canDim
        ? _Button(
            box: const ValueKey('accueil-goodnight'),
            fill: p.surface,
            ink: p.text,
            glyph: _night == _Night.dimmed ? _Glyph.check : _Glyph.moon,
            label: switch (_night) {
              _Night.ready => t.goodnight,
              _Night.dimmed => t.lightsAt30,
              _Night.nothingOn => t.nothingOn,
            },
            onTap: _goodnight,
          )
        : _Button(
            box: const ValueKey('accueil-goodnight'),
            fill: p.surface,
            ink: p.muted,
            glyph: _Glyph.moon,
            label: t.unavailable,
          );

    final leave = !knownAway
        ? _Button(
            box: const ValueKey('accueil-away'),
            fill: p.surface,
            ink: p.muted,
            glyph: _Glyph.leave,
            label: t.unavailable,
          )
        : away
        ? _Button(
            box: const ValueKey('accueil-away'),
            fill: p.amber,
            ink: p.onAmber,
            glyph: _Glyph.back,
            label: t.comeBack,
            onTap: _comeBack,
          )
        : _Button(
            box: const ValueKey('accueil-away'),
            fill: p.surface,
            ink: p.text,
            glyph: _Glyph.leave,
            label: armed ? t.leaveConfirm : t.leave,
            // two lines of it under the icon, in a button 100 px tall
            labelSize: armed ? 16 : 20,
            onTap: _leave,
          );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _touched,
      child: Padding(
        padding: _inset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            date,
            const SizedBox(height: 4),
            clock,
            const SizedBox(height: 16),
            weather,
            const Spacer(),
            SizedBox(
              height: 100,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: goodnight),
                  const SizedBox(width: 12),
                  Expanded(child: leave),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the two big buttons: its icon top left, its label bottom left.
/// No [onTap] is a button that does nothing (its entity is missing).
class _Button extends StatelessWidget {
  const _Button({
    required this.box,
    required this.fill,
    required this.ink,
    required this.glyph,
    required this.label,
    this.labelSize = 20,
    this.onTap,
  });

  /// The button's own box, for a test to find.
  final Key box;
  final Color fill, ink;
  final _Glyph glyph;
  final String label;
  final double labelSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // onTap: when the finger lifts, and not if it slid off to swipe
      onTap: onTap,
      child: DecoratedBox(
        key: box,
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Stroke(glyph, ink, key: ValueKey('accueil-icon-${glyph.name}')),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ardoiseText(size: labelSize, weight: FontWeight.w600, color: ink).copyWith(height: 1.2),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The mockup's button icons: 24-unit line drawings, stroke 2, round ends.
enum _Glyph { moon, check, leave, back }

class _Stroke extends StatelessWidget {
  const _Stroke(this.glyph, this.color, {super.key});
  final _Glyph glyph;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: 28, child: CustomPaint(painter: _StrokePainter(glyph, color)));
}

class _StrokePainter extends CustomPainter {
  const _StrokePainter(this.glyph, this.color);
  final _Glyph glyph;
  final Color color;

  static const _r2 = Radius.circular(2);
  static const _r8 = Radius.circular(8);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    canvas.drawPath(
      _path(),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  Path _path() => switch (glyph) {
    // M5 12l5 5L20 7
    _Glyph.check => Path()
      ..moveTo(5, 12)
      ..lineTo(10, 17)
      ..lineTo(20, 7),
    // M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z
    _Glyph.moon => Path()
      ..moveTo(20, 14.5)
      ..arcToPoint(const Offset(9.5, 4), radius: _r8)
      ..arcToPoint(const Offset(20, 14.5), radius: _r8, largeArc: true, clockwise: false)
      ..close(),
    // the door on the left, the arrow out of it
    _Glyph.leave => Path()
      ..moveTo(10, 4)
      ..lineTo(6, 4)
      ..arcToPoint(const Offset(4, 6), radius: _r2, clockwise: false)
      ..lineTo(4, 18)
      ..arcToPoint(const Offset(6, 20), radius: _r2, clockwise: false)
      ..lineTo(10, 20)
      ..moveTo(15, 8)
      ..lineTo(19, 12)
      ..lineTo(15, 16)
      ..moveTo(19, 12)
      ..lineTo(9, 12),
    // the door on the right, the arrow into it
    _Glyph.back => Path()
      ..moveTo(14, 4)
      ..lineTo(18, 4)
      ..arcToPoint(const Offset(20, 6), radius: _r2)
      ..lineTo(20, 18)
      ..arcToPoint(const Offset(18, 20), radius: _r2)
      ..lineTo(14, 20)
      ..moveTo(10, 8)
      ..lineTo(14, 12)
      ..lineTo(10, 16)
      ..moveTo(14, 12)
      ..lineTo(4, 12),
  };

  @override
  bool shouldRepaint(_StrokePainter old) => old.glyph != glyph || old.color != color;
}
