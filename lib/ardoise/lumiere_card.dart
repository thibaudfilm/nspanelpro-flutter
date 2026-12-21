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

// ---- a room ------------------------------------------------------------------

/// What a room's tile says, from the entities in it.
@immutable
class RoomState {
  const RoomState({required this.on, required this.percent, required this.broken});

  /// At least one of its entities is on.
  final bool on;

  /// The mean brightness, in percent, of its lamps that are on and say how
  /// bright they are; null when none does (all off, or the mirror's switch
  /// alone).
  final int? percent;

  /// Every entity in it is missing, unavailable or unknown. One bulb gone
  /// does not gray the living room: the others still answer.
  final bool broken;

  @override
  bool operator ==(Object other) =>
      other is RoomState && other.on == on && other.percent == percent && other.broken == broken;

  @override
  int get hashCode => Object.hash(on, percent, broken);

  @override
  String toString() => 'RoomState(on: $on, percent: $percent, broken: $broken)';
}

/// A room from its [members], in the order the dashboard lists them; null is
/// an entity HA does not have.
RoomState roomState(List<HaState?> members) {
  var on = false;
  var sum = 0.0;
  var lit = 0;
  for (final m in members) {
    if (m == null || !m.isOn) continue;
    on = true;
    final b = m.attributes['brightness'];
    if (b is num && b.isFinite) {
      sum += b;
      lit++;
    }
  }
  return RoomState(
    on: on,
    percent: lit == 0 ? null : _percentOf(sum / lit),
    broken: members.every((m) => m == null || m.isBroken),
  );
}

/// HA's 0–255 as the 0–100 on screen.
int _percentOf(num brightness) => (brightness * 100 / 255).round().clamp(0, 100);

enum _Glyph { sofa, bed, bath, sun }

/// A room as the dashboard writes it: `name` (shown as written), `entities`
/// (lamps and switches mixed), and `icon` - `sofa`, `bed` or `bath` - which,
/// left out, is read from the name (a bedroom, a bathroom, else a sofa).
class _Room {
  const _Room(this.name, this.entities, this.glyph);
  final String name;
  final List<String> entities;
  final _Glyph glyph;

  static List<_Room> of(CardConfig c) => [
    for (final r in c.listOr('rooms'))
      if (r is Map) _Room(r['name']?.toString() ?? '', _ids(r['entities']), _glyphOf(r['icon'], r['name'])),
  ];

  static List<String> _ids(Object? v) => switch (v) {
    final List<dynamic> l => [for (final e in l) if (e != null) e.toString()],
    final String s => [s],
    _ => const [],
  };

  static final _bath = RegExp('bain|bath|bad|douche|shower|toilet|wc');
  static final _bed = RegExp('chambre|bed|slaap|schlaf');

  static _Glyph _glyphOf(Object? icon, Object? name) {
    for (final g in const [_Glyph.sofa, _Glyph.bed, _Glyph.bath]) {
      if (icon?.toString() == g.name) return g;
    }
    final n = name?.toString().toLowerCase() ?? '';
    if (_bath.hasMatch(n)) return _Glyph.bath;
    if (_bed.hasMatch(n)) return _Glyph.bed;
    return _Glyph.sofa;
  }
}

// ---- the card ----------------------------------------------------------------

/// The Ardoise light page: a tile per room, and one tall slider for the
/// general level.
///
/// Config: `general` (the group of every dimmable lamp, whose brightness the
/// slider shows - lamps off this page included), `script` (called with
/// `niveau`, 0-255, when the finger lifts; it sets only the lamps that are on,
/// and at 0 turns them off), and `rooms`, a list of `{name, entities, icon}`.
///
/// A tile is amber while anything in its room is on, with the mean of its
/// lit lamps (« Allumé » when none of them gives a brightness); a touch turns
/// the whole room off, or on at each lamp's last level. A room whose entities
/// are all missing or unavailable says « Indisponible » and does nothing.
///
/// The slider's level is local while the finger is down: nothing goes to HA
/// before it lifts. The level let go stays on screen until HA reports another
/// one, or for 3 s. With nothing on it is gray and inert, and the header says
/// « Rien d’allumé ». A room or a level HA refuses shows HA's own at once.
class LumiereCard extends StatefulWidget {
  const LumiereCard({super.key, required this.config, required this.env});
  final CardConfig config;
  final PanelEnv env;

  @override
  State<LumiereCard> createState() => _LumiereCardState();
}

class _LumiereCardState extends State<LumiereCard> {
  /// How long a value sent waits for HA to agree before HA's is shown again.
  static const _hold = Duration(seconds: 3);

  /// How long the fill takes to reach a level it did not follow a finger to.
  static const _settleTime = Duration(milliseconds: 150);

  // The mockup, in the frame's 432 × 428: the title line, 14 px, then the
  // tiles and the slider, 376 px tall side by side, 12 px apart.
  static const _titleHeight = 28.0, _below = 14.0, _height = 376.0, _gap = 12.0;
  static const _sliderWidth = 140.0, _tileHeight = 85.0;

  /// Under this the fill does not reach the sun's top (24 + 30 of 376 px):
  /// the sun is drawn muted on the gray instead of dark on the amber.
  static const _sunCovered = 14;

  CardConfig get c => widget.config;
  String get _general => c.str('general') ?? '';
  String get _script => c.str('script') ?? '';
  HaState? get _generalState => widget.env.states.get(_general);

  List<_Room> _rooms = const [];
  Listenable? _house;

  /// The finger's level, 0-100, while it is down.
  double? _drag;

  /// The level let go, until HA reports another or [_hold] passes; and HA's
  /// level at the time, to tell when it has.
  int? _held, _heldOver;
  Timer? _holdDone;

  /// A room touched: what it was asked to be, until HA says so or [_hold]
  /// passes. Its lamps report one by one; without it, a room turned off
  /// would flick back on until the last of them had.
  final _asked = <int, bool>{};
  final _askedDone = <int, Timer>{};

  @override
  void initState() {
    super.initState();
    _rooms = _Room.of(c);
    _listen();
  }

  @override
  void didUpdateWidget(LumiereCard old) {
    super.didUpdateWidget(old);
    final before = [old.config['general'], for (final r in _rooms) ...[r.name, ...r.entities]];
    _rooms = _Room.of(c);
    final now = [c['general'], for (final r in _rooms) ...[r.name, ...r.entities]];
    if (!listEquals(before, now) || old.env.states != widget.env.states) {
      _house?.removeListener(_onHouse);
      for (final t in _askedDone.values) {
        t.cancel();
      }
      _askedDone.clear();
      _asked.clear();
      _listen();
    }
  }

  @override
  void dispose() {
    _holdDone?.cancel();
    for (final t in _askedDone.values) {
      t.cancel();
    }
    _house?.removeListener(_onHouse);
    super.dispose();
  }

  void _listen() {
    final states = widget.env.states;
    _house = Listenable.merge([
      states.listen(_general),
      for (final r in _rooms)
        for (final id in r.entities) states.listen(id),
    ])..addListener(_onHouse);
  }

  void _onHouse() {
    if (!mounted) return;
    setState(() {
      if (_held != null && _haLevel != _heldOver) _letGo();
      // the lamps went out under the finger: nothing left to set
      if (!_canSet) _drag = null;
      for (final i in [..._asked.keys]) {
        if (_roomState(i).on == _asked[i]) _settle(i);
      }
    });
  }

  // ---- the general level ------------------------------------------------------

  bool get _generalOn {
    final g = _generalState;
    return g != null && !g.isBroken && g.isOn;
  }

  bool get _canSet => _generalOn && _script.isNotEmpty;

  /// HA's level: the group's brightness while it is on (100 for one on that
  /// gives none), 0 while off, null while missing or unavailable.
  int? get _haLevel {
    final g = _generalState;
    if (g == null || g.isBroken) return null;
    if (!g.isOn) return 0;
    final b = g.attributes['brightness'];
    return b is num && b.isFinite ? _percentOf(b) : 100;
  }

  /// What the header and the slider show.
  int get _level => _drag?.round() ?? _held ?? _haLevel ?? 0;

  void _letGo() {
    _holdDone?.cancel();
    _held = _heldOver = null;
  }

  void _dragStart(DragStartDetails _) => setState(() => _drag = _level.toDouble());

  void _dragUpdate(DragUpdateDetails d, double height) {
    if (height <= 0) return;
    setState(() => _drag = ((_drag ?? _level.toDouble()) - d.delta.dy / height * 100).clamp(0, 100));
  }

  void _dragCancel() => setState(() => _drag = null);

  /// The finger lifted: the one command of the gesture.
  void _dragEnd(DragEndDetails _) {
    final v = _drag;
    if (v == null) return;
    final p = v.round();
    _holdDone?.cancel();
    final hold = _holdDone = Timer(_hold, () {
      if (mounted) setState(_letGo);
    });
    unawaited(
      widget.env.conn.callService('script', 'turn_on', {
        'entity_id': _script,
        'variables': {'niveau': (p * 2.55).round()},
      }).then((ok) {
        // refused: HA's level at once - unless let go again since
        if (ok || !mounted || !identical(_holdDone, hold)) return;
        setState(_letGo);
      }),
    );
    setState(() {
      _heldOver = _haLevel;
      _held = p;
      _drag = null;
    });
  }

  // ---- the rooms --------------------------------------------------------------

  RoomState _roomState(int i) => roomState([for (final id in _rooms[i].entities) widget.env.states.get(id)]);

  void _settle(int i) {
    _askedDone.remove(i)?.cancel();
    _asked.remove(i);
  }

  void _toggle(int i) {
    final on = _asked[i] ?? _roomState(i).on;
    _askedDone[i]?.cancel();
    final hold = _askedDone[i] = Timer(_hold, () {
      if (mounted) setState(() => _settle(i));
    });
    unawaited(
      widget.env.conn.callService('homeassistant', on ? 'turn_off' : 'turn_on', {
        'entity_id': [..._rooms[i].entities],
      }).then((ok) {
        // refused: the room as HA has it, at once - unless touched again since
        if (ok || !mounted || !identical(_askedDone[i], hold)) return;
        setState(() => _settle(i));
      }),
    );
    setState(() => _asked[i] = !on);
  }

  // ---- the page ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final p = ArdoiseScope.of(context);
    final t = L.of(context);
    final g = _generalState;
    final level = _level;

    final heading = g == null || g.isBroken
        ? Text(t.unavailable, style: ardoiseText(size: 16, color: p.muted))
        : !_generalOn
        ? Text(t.nothingOn, style: ardoiseText(size: 16, color: p.muted))
        : Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${t.general} ', style: ardoiseText(size: 16, color: p.muted)),
                TextSpan(text: percent(level), style: ardoiseText(size: 22, weight: FontWeight.w600, color: p.text)),
              ],
            ),
          );

    final title = SizedBox(
      height: _titleHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              t.lightTitle,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: ardoiseText(size: 22, weight: FontWeight.w600, color: p.text).copyWith(height: _titleHeight / 22),
            ),
          ),
          // over the slider, as wide as it
          SizedBox(
            width: _sliderWidth,
            child: DefaultTextStyle.merge(
              textAlign: TextAlign.center,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              child: heading,
            ),
          ),
        ],
      ),
    );

    final rooms = LayoutBuilder(
      builder: (context, box) {
        final n = _rooms.length;
        // four rooms are the mockup's 85 px each; more share the height
        final each = n == 0 ? 0.0 : ((box.maxHeight - _gap * (n - 1)) / n).clamp(0.0, _tileHeight);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(height: _gap),
              SizedBox(height: each, child: _tile(i, p, t)),
            ],
          ],
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        const SizedBox(height: _below),
        Flexible(
          child: SizedBox(
            height: _height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: rooms),
                const SizedBox(width: _gap),
                SizedBox(width: _sliderWidth, child: _slider(p, t, level)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tile(int i, ArdoisePalette p, Strings t) {
    final room = _rooms[i];
    final s = _roomState(i);
    final on = !s.broken && (_asked[i] ?? s.on);
    final label = s.broken
        ? t.unavailable
        : !on
        ? t.lightOff
        // asked on and HA not there yet: no level to show
        : s.on && s.percent != null
        ? percent(s.percent!)
        : t.lightOn;
    return _Tile(
      box: ValueKey('ardoise-room-${room.name}'),
      name: room.name,
      glyph: room.glyph,
      label: label,
      on: on,
      fill: on ? p.amber : p.surface,
      ink: on ? p.onAmber : (s.broken ? p.muted : p.text),
      labelInk: on ? p.onAmber : p.muted,
      onTap: s.broken ? null : () => _toggle(i),
    );
  }

  Widget _slider(ArdoisePalette p, Strings t, int level) {
    final lit = _generalOn;
    final canSet = _canSet;
    final shown = lit ? (_drag ?? level.toDouble()) : 0.0;
    return LayoutBuilder(
      builder: (context, box) => Semantics(
        label: t.general,
        value: lit ? percent(level) : null,
        enabled: canSet,
        child: GestureDetector(
          key: const Key('ardoise-slider'),
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: canSet ? _dragStart : null,
          onVerticalDragUpdate: canSet ? (d) => _dragUpdate(d, box.maxHeight) : null,
          onVerticalDragEnd: canSet ? _dragEnd : null,
          onVerticalDragCancel: canSet ? _dragCancel : null,
          // the slider repaints on its own while the finger moves
          child: RepaintBoundary(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: ColoredBox(
                color: p.surface,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (lit)
                      TweenAnimationBuilder<double>(
                        tween: Tween(end: shown / 100),
                        // under the finger it follows at once
                        duration: _drag != null ? Duration.zero : _settleTime,
                        builder: (context, v, fill) => Transform(
                          alignment: Alignment.bottomCenter,
                          transform: Matrix4.diagonal3Values(1, v, 1),
                          child: fill,
                        ),
                        child: ColoredBox(key: const ValueKey('ardoise-slider-fill'), color: p.amber),
                      ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 24),
                        child: _Stroke(_Glyph.sun, lit && shown >= _sunCovered ? p.onAmber : p.muted, size: 30),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A room's tile: its icon and name on the left, its state on the right. No
/// [onTap] is a room that cannot be reached.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.box,
    required this.name,
    required this.glyph,
    required this.label,
    required this.on,
    required this.fill,
    required this.ink,
    required this.labelInk,
    this.onTap,
  });

  /// The tile's own box, for a test to find.
  final Key box;
  final String name, label;
  final _Glyph glyph;
  final bool on;
  final Color fill, ink, labelInk;
  final VoidCallback? onTap;

  /// The most the state takes of the 244 px inside a tile, so « Salle de
  /// bain » (111 px at 19/600) keeps its whole name beside « Indisponible »
  /// (95 px at 17), which shrinks a little. « 100 % », « Éteint » and
  /// « Allumé » fit as they are.
  static const _labelMax = 82.0;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    toggled: onTap == null ? null : on,
    label: '$name, $label',
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // when the finger lifts, and not if it slid off to swipe
      onTap: onTap,
      child: DecoratedBox(
        key: box,
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              _Stroke(glyph, ink, size: 26),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: ardoiseText(size: 19, weight: FontWeight.w600, color: ink),
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _labelMax),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(label, maxLines: 1, softWrap: false, style: ardoiseText(size: 17, color: labelInk)),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The mockup's icons: 24-unit line drawings, stroke 2, round ends.
class _Stroke extends StatelessWidget {
  const _Stroke(this.glyph, this.color, {required this.size});
  final _Glyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: size, child: CustomPaint(painter: _StrokePainter(glyph, color)));
}

class _StrokePainter extends CustomPainter {
  const _StrokePainter(this.glyph, this.color);
  final _Glyph glyph;
  final Color color;

  static const _r2 = Radius.circular(2);
  static const _r15 = Radius.circular(1.5);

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
    // M4 11V8a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v3
    // M2 13a2 2 0 0 1 4 0v2h12v-2a2 2 0 0 1 4 0v5H2z  M5 18v2  M19 18v2
    _Glyph.sofa => Path()
      ..moveTo(4, 11)
      ..lineTo(4, 8)
      ..arcToPoint(const Offset(6, 6), radius: _r2)
      ..lineTo(18, 6)
      ..arcToPoint(const Offset(20, 8), radius: _r2)
      ..lineTo(20, 11)
      ..moveTo(2, 13)
      ..arcToPoint(const Offset(6, 13), radius: _r2)
      ..lineTo(6, 15)
      ..lineTo(18, 15)
      ..lineTo(18, 13)
      ..arcToPoint(const Offset(22, 13), radius: _r2)
      ..lineTo(22, 18)
      ..lineTo(2, 18)
      ..close()
      ..moveTo(5, 18)
      ..lineTo(5, 20)
      ..moveTo(19, 18)
      ..lineTo(19, 20),
    // M2 4v16  M2 8h18a2 2 0 0 1 2 2v10  M2 17h20  M6 8v9
    _Glyph.bed => Path()
      ..moveTo(2, 4)
      ..lineTo(2, 20)
      ..moveTo(2, 8)
      ..lineTo(20, 8)
      ..arcToPoint(const Offset(22, 10), radius: _r2)
      ..lineTo(22, 20)
      ..moveTo(2, 17)
      ..lineTo(22, 17)
      ..moveTo(6, 8)
      ..lineTo(6, 17),
    // M9 6 6.5 3.5a1.5 1.5 0 0 0-1-.5C4.7 3 4 3.7 4 4.5V17a2 2 0 0 0 2 2h12
    // a2 2 0 0 0 2-2v-5  M10 5 8 7  M2 12h20  M7 19v2  M17 19v2
    _Glyph.bath => Path()
      ..moveTo(9, 6)
      ..lineTo(6.5, 3.5)
      ..arcToPoint(const Offset(5.5, 3), radius: _r15, clockwise: false)
      ..cubicTo(4.7, 3, 4, 3.7, 4, 4.5)
      ..lineTo(4, 17)
      ..arcToPoint(const Offset(6, 19), radius: _r2, clockwise: false)
      ..lineTo(18, 19)
      ..arcToPoint(const Offset(20, 17), radius: _r2, clockwise: false)
      ..lineTo(20, 12)
      ..moveTo(10, 5)
      ..lineTo(8, 7)
      ..moveTo(2, 12)
      ..lineTo(22, 12)
      ..moveTo(7, 19)
      ..lineTo(7, 21)
      ..moveTo(17, 19)
      ..lineTo(17, 21),
    // a circle of 4, and eight rays
    _Glyph.sun => Path()
      ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 4))
      ..moveTo(12, 2)
      ..lineTo(12, 4)
      ..moveTo(12, 20)
      ..lineTo(12, 22)
      ..moveTo(4.9, 4.9)
      ..lineTo(6.3, 6.3)
      ..moveTo(17.7, 17.7)
      ..lineTo(19.1, 19.1)
      ..moveTo(2, 12)
      ..lineTo(4, 12)
      ..moveTo(20, 12)
      ..lineTo(22, 12)
      ..moveTo(4.9, 19.1)
      ..lineTo(6.3, 17.7)
      ..moveTo(17.7, 6.3)
      ..lineTo(19.1, 4.9),
  };

  @override
  bool shouldRepaint(_StrokePainter old) => old.glyph != glyph || old.color != color;
}
