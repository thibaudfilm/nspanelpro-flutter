import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../cards/env.dart';
import '../config/dashboard.dart';
import '../ha/states.dart';
import '../l10n/strings.dart';
import 'format.dart';
import 'palette.dart';
import 'scope.dart';

// ---- the numbers -------------------------------------------------------------

/// The setpoints the page asks for: 0,5° steps, from 5 to 25.
const _lowest = 5.0, _highest = 25.0, _step = 0.5;

/// [value] one step up ([direction] 1) or down (−1): 0,5°, kept between 5
/// and 25, on the tenth. A setpoint already past a bound - set from the Tado
/// app, say - is never moved the wrong way: + on 26° leaves 26°, − brings it
/// to 25°.
double stepSetpoint(double value, int direction) {
  if (direction == 0) return value;
  final next = _tenth((value + _step * direction.sign).clamp(_lowest, _highest));
  return (next - value) * direction < 0 ? value : next;
}

/// « Dedans »: the mean of the [sensors] that give a number, on the tenth;
/// null when none does. A sensor HA does not have is null.
double? insideMean(List<HaState?> sensors) {
  var sum = 0.0;
  var n = 0;
  for (final s in sensors) {
    final v = _reading(s);
    if (v == null) continue;
    sum += v;
    n++;
  }
  return n == 0 ? null : _tenth(sum / n);
}

/// [v] on the tenth, half away from zero. The float noise goes first: the
/// mean of 18,2 and 18,9 comes out as 18,549999…, and is 18,6.
double _tenth(num v) => (double.parse(v.toStringAsFixed(6)) * 10).round() / 10;

/// A sensor's number, null while it has none.
num? _reading(HaState? s) {
  final v = s?.numeric;
  return v != null && v.isFinite ? v : null;
}

/// A numeric attribute, null while it is missing or not a number.
double? _number(HaState? s, String key) {
  final v = s?.attributes[key];
  return v is num && v.isFinite ? v.toDouble() : null;
}

/// HA's setpoint for a thermostat.
double? _setpoint(HaState? s) => _number(s, 'temperature');

/// Two setpoints are the same to a twentieth: HA and the page may not write
/// 20,8 with the same last bit.
bool _same(double a, double b) => (a - b).abs() < 0.05;

// ---- a zone ------------------------------------------------------------------

/// A zone as the dashboard writes it: `name` (shown as written), `climate`
/// (its Tado thermostat) and `sensor` (the room's own thermometer).
@immutable
class _Zone {
  const _Zone(this.name, this.climate, this.sensor);
  final String name, climate, sensor;

  static List<_Zone> of(CardConfig c) => [
    for (final z in c.listOr('zones'))
      if (z is Map) _Zone(z['name']?.toString() ?? '', z['climate']?.toString() ?? '', z['sensor']?.toString() ?? ''),
  ];

  @override
  bool operator ==(Object other) =>
      other is _Zone && other.name == name && other.climate == climate && other.sensor == sensor;

  @override
  int get hashCode => Object.hash(name, climate, sensor);
}

/// A setpoint touched on the page and not yet HA's.
class _Ask {
  /// What the zone shows; null when it shows HA's.
  double? value;

  /// The request for [value] has gone.
  bool sent = false;

  /// The value of the last request that went, until HA reports it, it is
  /// refused or its 15 s are up: while it is on its way, HA's setpoint is
  /// not the one Tado will end on.
  double? lastSent;

  /// The 2 s after the last touch; the 15 s after the request.
  Timer? wait, hold;

  /// Counts the touches, so a refusal that comes back after another touch
  /// does not wipe the new value.
  int touches = 0;

  /// HA's setpoint shown again, nothing waited for.
  void drop() {
    wait?.cancel();
    hold?.cancel();
    wait = hold = null;
    value = lastSent = null;
    sent = false;
  }

  /// Whether [v] is worth a request, HA saying [ha]: HA does not have it, or
  /// another value is on its way and would land over it - 21 sent, then back
  /// to 20 before Tado has confirmed, is a 20 to send though HA still says 20.
  bool worthSending(double v, double ha) {
    final inFlight = lastSent;
    return !_same(ha, v) || (inFlight != null && !_same(inFlight, v));
  }
}

// ---- the card ----------------------------------------------------------------

/// The Ardoise heating page: the outside temperature, the mean inside, and a
/// row per Tado zone with its reading, its setpoint and − / + buttons.
///
/// Config: `outside` (a numeric sensor), `away` (the `input_boolean` that
/// says the flat is empty) and `zones`, a list of `{name, climate, sensor}`.
///
/// A zone reads its own sensor, or the thermostat's `current_temperature`
/// while the sensor has no number; « Dedans » is the mean of the sensors
/// alone. The flame (amber) shows while `hvac_action` is `heating`.
///
/// − and + step the setpoint by 0,5° between 5 and 25, from the value shown.
/// It changes on screen at once, and goes to `climate.set_temperature` 2 s
/// after the last finger left the page - a burst of touches is one request
/// to Tado, and nothing goes while a finger is down. Nothing goes either when
/// the value is HA's already, unless another value is still on its way to
/// Tado (it would land over it). The value sent stays on screen until HA
/// reports it, or for 15 s; a refused request shows HA's own at once. A burst
/// still waiting when the page goes (two swipes away, HA turning the page)
/// is sent as it goes, by the same rule.
///
/// The buttons do nothing on a zone that is off (« Arrêt » in place of the
/// setpoint: the page never turns the heating on), one HA gives no setpoint
/// for, one missing or unavailable (« Indisponible », grayed), or while the
/// flat is empty (« Mode absent » by the title: the away automation sets
/// 16° and the page does not argue with it). A burst still waiting when one
/// of these comes about is dropped.
class ChauffageCard extends StatefulWidget {
  const ChauffageCard({super.key, required this.config, required this.env});
  final CardConfig config;
  final PanelEnv env;

  @override
  State<ChauffageCard> createState() => _ChauffageCardState();
}

class _ChauffageCardState extends State<ChauffageCard> {
  /// How long after the last touch the request goes.
  static const _quiet = Duration(seconds: 2);

  /// How long a value sent waits for HA to agree before HA's is shown again.
  static const _hold = Duration(seconds: 15);

  // The mockup, in the frame's 432 × 428: the title's 28 px line, 12 px, the
  // two readings (a 19 px label, 4 px, a 38 px value), 18 px, then the zones,
  // 86 px tall and 10 px apart.
  static const _titleHeight = 28.0, _titleBelow = 12.0;
  static const _labelHeight = 19.0, _labelBelow = 4.0, _valueSize = 38.0, _readingsBelow = 18.0;
  static const _zoneHeight = 86.0, _zoneGap = 10.0;

  // Inside a zone: 18 px in on the left, 14 on the right; the name (a 23 px
  // line), 4 px, the reading (19 px); the buttons 52 px round, 6 px either
  // side of the setpoint's 78.
  static const _nameHeight = 23.0, _detailHeight = 19.0;
  static const _button = 52.0, _buttonGap = 6.0, _setpointWidth = 78.0;

  CardConfig get c => widget.config;
  String _id(String key) => c.str(key) ?? '';
  HaStates get _states => widget.env.states;

  List<_Zone> _zones = const [];
  Listenable? _house;

  /// Per thermostat: the setpoint touched and not yet HA's.
  final _asks = <String, _Ask>{};

  /// The fingers on the page now.
  final _fingers = <int>{};

  @override
  void initState() {
    super.initState();
    _zones = _Zone.of(c);
    _listen();
  }

  @override
  void didUpdateWidget(ChauffageCard old) {
    super.didUpdateWidget(old);
    final zones = _Zone.of(c);
    final same =
        listEquals(zones, _zones) &&
        old.config['outside'] == c['outside'] &&
        old.config['away'] == c['away'] &&
        old.env.states == widget.env.states;
    _zones = zones;
    if (!same) {
      _house?.removeListener(_onHouse);
      _forget();
      _listen();
    }
  }

  @override
  void dispose() {
    _flush();
    _forget();
    _house?.removeListener(_onHouse);
    super.dispose();
  }

  /// The page is going with a burst still waiting: it goes now rather than
  /// never - the tenant saw the new setpoint. Same rule as [_send]; nothing
  /// to show any more, so no hold and no answer to wait for. Not on
  /// [didUpdateWidget]: another house's connection is no place for it.
  void _flush() {
    final conn = widget.env.conn;
    for (final MapEntry(key: id, value: ask) in _asks.entries) {
      final v = ask.value;
      final ha = _setpoint(_states.get(id));
      if (v == null || ask.sent || !_settable(id) || ha == null || !ask.worthSending(v, ha)) continue;
      unawaited(conn.callService('climate', 'set_temperature', {'entity_id': id, 'temperature': v}));
    }
  }

  void _forget() {
    for (final a in _asks.values) {
      a.drop();
    }
    _asks.clear();
  }

  void _listen() {
    _house = Listenable.merge([
      _states.listen(_id('outside')),
      _states.listen(_id('away')),
      for (final z in _zones) ...[_states.listen(z.climate), _states.listen(z.sensor)],
    ])..addListener(_onHouse);
  }

  void _onHouse() {
    if (!mounted) return;
    setState(() {
      for (final MapEntry(key: id, value: ask) in _asks.entries) {
        if (ask.value == null) continue;
        // the zone can no longer be set: the away automation, the zone
        // turned off, Tado gone
        if (!_settable(id)) {
          ask.drop();
          continue;
        }
        final ha = _setpoint(_states.get(id))!;
        // HA has the request that went: nothing of ours is on its way
        final inFlight = ask.lastSent;
        if (inFlight != null && _same(ha, inFlight)) ask.lastSent = null;
        // HA has what is shown, and nothing will land over it
        if (!ask.worthSending(ask.value!, ha)) ask.drop();
      }
    });
  }

  bool get _away => _states.get(_id('away'))?.state == 'on';

  /// − and + do something on [climate]: it is there, heating or on its
  /// schedule, gives a setpoint, and the flat is not empty.
  bool _settable(String climate) {
    final s = _states.get(climate);
    return s != null && !s.isBroken && s.state != 'off' && !_away && _setpoint(s) != null;
  }

  // ---- touches ----------------------------------------------------------------

  void _touch(String climate, int direction) {
    if (!_settable(climate)) return;
    final ask = _asks.putIfAbsent(climate, _Ask.new);
    final from = ask.value ?? _setpoint(_states.get(climate))!;
    setState(() {
      // a new value: the one sent before is no longer what is waited for
      ask.hold?.cancel();
      ask.hold = null;
      ask.value = stepSetpoint(from, direction);
      ask.sent = false;
      ask.touches++;
    });
    _arm(climate);
  }

  /// The 2 s from now, for a value not yet sent - or from when the last
  /// finger lifts, if one is still on the page.
  void _arm(String climate) {
    final ask = _asks[climate];
    if (ask == null) return;
    ask.wait?.cancel();
    ask.wait = ask.value == null || ask.sent || _fingers.isNotEmpty ? null : Timer(_quiet, () => _send(climate, ask));
  }

  void _fingerDown(PointerDownEvent e) {
    _fingers.add(e.pointer);
    for (final a in _asks.values) {
      a.wait?.cancel();
      a.wait = null;
    }
  }

  void _fingerUp(PointerEvent e) {
    if (!_fingers.remove(e.pointer) || _fingers.isNotEmpty) return;
    for (final id in [..._asks.keys]) {
      _arm(id);
    }
  }

  /// The one request of a burst.
  void _send(String climate, _Ask ask) {
    if (!mounted || !identical(_asks[climate], ask)) return;
    ask.wait = null;
    final v = ask.value;
    if (v == null || ask.sent) return;
    final ha = _setpoint(_states.get(climate));
    if (!_settable(climate) || ha == null || !ask.worthSending(v, ha)) {
      setState(ask.drop);
      return;
    }
    ask.sent = true;
    ask.lastSent = v;
    final touches = ask.touches;
    ask.hold = Timer(_hold, () {
      if (mounted) setState(ask.drop);
    });
    unawaited(
      widget.env.conn.callService('climate', 'set_temperature', {'entity_id': climate, 'temperature': v}).then((ok) {
        if (ok || !mounted || !identical(_asks[climate], ask)) return;
        setState(() {
          // refused: that value will not land
          final inFlight = ask.lastSent;
          if (inFlight != null && _same(inFlight, v)) ask.lastSent = null;
          // and HA's own setpoint at once - unless touched again since
          if (ask.touches == touches && ask.sent) ask.drop();
        });
      }),
    );
  }

  // ---- the page ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final p = ArdoiseScope.of(context);
    final t = L.of(context);
    final outside = _reading(_states.get(_id('outside')));
    final inside = insideMean([for (final z in _zones) _states.get(z.sensor)]);

    final title = SizedBox(
      height: _titleHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              t.heatingTitle,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: ardoiseText(size: 22, weight: FontWeight.w600, color: p.text).copyWith(height: _titleHeight / 22),
            ),
          ),
          if (_away) ...[
            const SizedBox(width: 12),
            Text(
              t.awayMode,
              maxLines: 1,
              softWrap: false,
              style: ardoiseText(size: 16, weight: FontWeight.w600, color: p.amberText),
            ),
          ],
        ],
      ),
    );

    final readings = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _figure(t.outside, outside == null ? null : degrees(outside), p, t)),
        const SizedBox(width: 12),
        Expanded(child: _figure(t.inside, inside == null ? null : degrees(inside, decimals: 1), p, t)),
      ],
    );

    final zones = LayoutBuilder(
      builder: (context, box) {
        final n = _zones.length;
        // three zones are the mockup's 86 px each; more share the height
        final each = n == 0 ? 0.0 : ((box.maxHeight - _zoneGap * (n - 1)) / n).clamp(0.0, _zoneHeight);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(height: _zoneGap),
              SizedBox(height: each, child: _zone(_zones[i], p, t)),
            ],
          ],
        );
      },
    );

    return Listener(
      // every finger on the page holds the requests back, not only those on
      // a button: a swipe to the next page sends nothing while it is down
      behavior: HitTestBehavior.translucent,
      onPointerDown: _fingerDown,
      onPointerUp: _fingerUp,
      onPointerCancel: _fingerUp,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          title,
          const SizedBox(height: _titleBelow),
          readings,
          const SizedBox(height: _readingsBelow),
          Expanded(child: zones),
        ],
      ),
    );
  }

  /// « Dehors » or « Dedans » over its value; « Indisponible » without one.
  Widget _figure(String label, String? value, ArdoisePalette p, Strings t) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: ardoiseText(size: 16, color: p.muted).copyWith(height: _labelHeight / 16),
      ),
      const SizedBox(height: _labelBelow),
      SizedBox(
        height: _valueSize,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            value ?? t.unavailable,
            maxLines: 1,
            softWrap: false,
            // the mockup's 300: Albert Sans is bundled at 200 and 400, and a
            // light weight missing falls back to the lighter one, as CSS has it
            style: ardoiseText(
              size: _valueSize,
              weight: FontWeight.w200,
              color: value == null ? p.muted : p.text,
            ).copyWith(height: 1),
          ),
        ),
      ),
    ],
  );

  Widget _zone(_Zone z, ArdoisePalette p, Strings t) {
    final s = _states.get(z.climate);
    final broken = s == null || s.isBroken;
    final off = !broken && s.state == 'off';
    // an unavailable thermostat may keep its last attributes: none shown
    final setpoint = broken ? null : _asks[z.climate]?.value ?? _setpoint(s);
    final current = _reading(_states.get(z.sensor)) ?? _number(s, 'current_temperature');
    final heating = !broken && s.attributes['hvac_action'] == 'heating';
    final can = _settable(z.climate);
    final ink = broken ? p.muted : p.text;

    final detail = broken
        ? Text(t.unavailable, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: _detailStyle(p))
        : Row(
            children: [
              if (heating) ...[
                _Stroke(_Glyph.flame, p.amberText, size: 16, key: Key('flame-${z.climate}')),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  '${t.current} ${degrees(current, decimals: 1)}',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: _detailStyle(p),
                ),
              ),
            ],
          );

    return DecoratedBox(
      key: ValueKey('zone-${z.climate}'),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 14, 0),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    z.name,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: ardoiseText(
                      size: 19,
                      weight: FontWeight.w600,
                      color: ink,
                    ).copyWith(height: _nameHeight / 19),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(height: _detailHeight, child: detail),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _RoundButton(
              key: Key('minus-${z.climate}'),
              glyph: _Glyph.minus,
              fill: p.button,
              ink: can ? p.text : p.muted,
              onTap: can ? () => _touch(z.climate, -1) : null,
            ),
            const SizedBox(width: _buttonGap),
            SizedBox(
              width: _setpointWidth,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  off ? t.heatingOff : degrees(setpoint, decimals: 1),
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  // the mockup's 500, at the 400 that CSS would fall back to
                  style: ardoiseText(size: 28, color: off || broken || setpoint == null ? p.muted : p.text),
                ),
              ),
            ),
            const SizedBox(width: _buttonGap),
            _RoundButton(
              key: Key('plus-${z.climate}'),
              glyph: _Glyph.plus,
              fill: p.button,
              ink: can ? p.text : p.muted,
              onTap: can ? () => _touch(z.climate, 1) : null,
            ),
          ],
        ),
      ),
    );
  }

  TextStyle _detailStyle(ArdoisePalette p) =>
      ardoiseText(size: 16, color: p.muted).copyWith(height: _detailHeight / 16);
}

/// − or +: 52 px round. No [onTap] is a button that does nothing; it is
/// drawn with a muted sign.
class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.glyph, required this.fill, required this.ink, this.onTap});
  final _Glyph glyph;
  final Color fill, ink;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // when the finger lifts, and not if it slid off to swipe
      onTap: onTap,
      child: SizedBox.square(
        dimension: _ChauffageCardState._button,
        child: DecoratedBox(
          decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
          child: Center(child: _Stroke(glyph, ink, size: 22)),
        ),
      ),
    ),
  );
}

/// The mockup's signs: 24-unit line drawings, stroke 2,4, round ends.
enum _Glyph { minus, plus, flame }

class _Stroke extends StatelessWidget {
  const _Stroke(this.glyph, this.color, {super.key, required this.size});
  final _Glyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _StrokePainter(glyph, color)),
  );
}

class _StrokePainter extends CustomPainter {
  const _StrokePainter(this.glyph, this.color);
  final _Glyph glyph;
  final Color color;

  static const _r25 = Radius.circular(2.5);
  static const _r7 = Radius.circular(7);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    canvas.drawPath(
      _path(),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  Path _path() => switch (glyph) {
    // M5 12h14
    _Glyph.minus =>
      Path()
        ..moveTo(5, 12)
        ..lineTo(19, 12),
    // M5 12h14M12 5v14
    _Glyph.plus =>
      Path()
        ..moveTo(5, 12)
        ..lineTo(19, 12)
        ..moveTo(12, 5)
        ..lineTo(12, 19),
    // M8.5 14.5A2.5 2.5 0 0 0 11 12c0-1.4-.5-2-1-3-1.1-2.1-.2-4.1 2-6
    // .5 2.5 2 4.9 4 6.5 2 1.6 3 3.5 3 5.5a7 7 0 1 1-14 0c0-1.2.4-2.3 1-3
    // a2.5 2.5 0 0 0 2.5 2.5z
    _Glyph.flame =>
      Path()
        ..moveTo(8.5, 14.5)
        ..arcToPoint(const Offset(11, 12), radius: _r25, clockwise: false)
        ..cubicTo(11, 10.6, 10.5, 10, 10, 9)
        ..cubicTo(8.9, 6.9, 9.8, 4.9, 12, 3)
        ..cubicTo(12.5, 5.5, 14, 7.9, 16, 9.5)
        ..cubicTo(18, 11.1, 19, 13, 19, 15)
        ..arcToPoint(const Offset(5, 15), radius: _r7, largeArc: true)
        ..cubicTo(5, 13.8, 5.4, 12.7, 6, 12)
        ..arcToPoint(const Offset(8.5, 14.5), radius: _r25, clockwise: false)
        ..close(),
  };

  @override
  bool shouldRepaint(_StrokePainter old) => old.glyph != glyph || old.color != color;
}
