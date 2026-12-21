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

// ---- a row -------------------------------------------------------------------

/// Which way a row's blinds go: HA's word for it, or the page's own after a
/// touch.
enum CoverMotion { none, opening, closing }

/// What a row of blinds says, from the covers in it.
@immutable
class CoverRowState {
  const CoverRowState({required this.label, required this.openFraction, required this.motion, required this.broken});

  /// « Ouvert », « Fermé », « Ouvert à N % », « S’ouvre… », « Se ferme… »,
  /// or « Indisponible ».
  final String label;

  /// 1 open, 0 closed: the mean of its covers that say; null when none does.
  final double? openFraction;

  /// The motion shown, and the button lit for it.
  final CoverMotion motion;

  /// Every cover in it is missing, unavailable or unknown. One of the living
  /// room's two gone does not gray the row: the other still answers.
  final bool broken;

  @override
  bool operator ==(Object other) =>
      other is CoverRowState &&
      other.label == label &&
      other.openFraction == openFraction &&
      other.motion == motion &&
      other.broken == broken;

  @override
  int get hashCode => Object.hash(label, openFraction, motion, broken);

  @override
  String toString() =>
      'CoverRowState(label: $label, openFraction: $openFraction, motion: ${motion.name}, broken: $broken)';
}

/// A row from its [members], in the order the dashboard lists them; null is
/// a cover HA does not have.
///
/// The motion is HA's when a cover reports `opening` or `closing` (the first
/// of them that does), else [local], the page's own after a touch. The
/// opening is the mean of `current_position / 100`; a cover that gives no
/// position is 1 while `open` and 0 while `closed`.
CoverRowState coverRowState(Strings t, List<HaState?> members, {CoverMotion local = CoverMotion.none}) {
  if (_allBroken(members)) {
    return CoverRowState(label: t.unavailable, openFraction: null, motion: CoverMotion.none, broken: true);
  }
  var sum = 0.0;
  var n = 0;
  for (final m in members) {
    if (m == null || m.isBroken) continue;
    final f = _fraction(m);
    if (f == null) continue;
    sum += f;
    n++;
  }
  final open = n == 0 ? null : sum / n;
  final reported = _reported(members);
  final motion = reported != CoverMotion.none ? reported : local;
  return CoverRowState(
    label: switch (motion) {
      CoverMotion.opening => t.blindOpening,
      CoverMotion.closing => t.blindClosing,
      CoverMotion.none => _still(t, open),
    },
    openFraction: open,
    motion: motion,
    broken: false,
  );
}

bool _allBroken(List<HaState?> members) => members.every((m) => m == null || m.isBroken);

/// The motion HA reports for a row: the first of its covers that moves.
CoverMotion _reported(List<HaState?> members) {
  for (final m in members) {
    switch (m?.state) {
      case 'opening':
        return CoverMotion.opening;
      case 'closing':
        return CoverMotion.closing;
    }
  }
  return CoverMotion.none;
}

/// A cover's opening, 0 to 1; null while it gives neither a position nor an
/// end it is at.
double? _fraction(HaState s) {
  final p = s.attributes['current_position'];
  if (p is num && p.isFinite) return (p / 100).clamp(0.0, 1.0).toDouble();
  return switch (s.state) {
    'open' => 1,
    'closed' => 0,
    _ => null,
  };
}

/// A row at rest. What rounds to 100 % is « Ouvert », to 0 « Fermé »: never
/// « Ouvert à 100 % ».
String _still(Strings t, double? open) {
  if (open == null) return t.unavailable;
  final pct = (open * 100).round();
  if (pct >= 100) return t.blindOpen;
  if (pct <= 0) return t.blindClosed;
  return t.blindOpenAt(percent(pct));
}

/// A row as the dashboard writes it: `name` (shown as written), `entities`
/// (its covers, given the same orders) and `travel`, the seconds a blind
/// that never reports moving takes to go from one end to the other.
@immutable
class _Cover {
  const _Cover(this.name, this.entities, this.travel);
  final String name;
  final List<String> entities;
  final Duration? travel;

  static List<_Cover> of(CardConfig c) => [
    for (final r in c.listOr('covers'))
      if (r is Map) _Cover(r['name']?.toString() ?? '', _ids(r['entities']), _seconds(r['travel'])),
  ];

  static List<String> _ids(Object? v) => switch (v) {
    final List<dynamic> l => [for (final e in l) if (e != null) e.toString()],
    final String s => [s],
    _ => const [],
  };

  static Duration? _seconds(Object? v) {
    final s = v is num ? v : num.tryParse(v?.toString() ?? '');
    return s != null && s.isFinite && s > 0 ? Duration(milliseconds: (s * 1000).round()) : null;
  }

  @override
  bool operator ==(Object other) =>
      other is _Cover && other.name == name && listEquals(other.entities, entities) && other.travel == travel;

  @override
  int get hashCode => Object.hash(name, Object.hashAll(entities), travel);
}

/// The motion a touch set on a row, until it ends.
class _Local {
  CoverMotion motion = CoverMotion.none;
  Timer? ends;

  /// Counts the orders, so a refusal that comes back after another touch
  /// does not end the new motion.
  int orders = 0;

  void clear() {
    ends?.cancel();
    ends = null;
    motion = CoverMotion.none;
  }
}

// ---- the card ----------------------------------------------------------------

/// The Ardoise blinds page: a row per window, with a pictogram of the blind,
/// its state, and ▲ / ▼.
///
/// Config: `covers`, a list of `{name, entities, travel}`. Every order for a
/// row goes to all its entities as one list: the living room's two blinds
/// move together, and the row shows the mean of their positions.
///
/// ▲ opens, ▼ closes, when the finger lifts. While the row moves, the button
/// of its way is amber with a stop square, and a touch on it sends
/// `cover.stop_cover`; the other button sends its own order instead.
///
/// The motion shown is HA's while a cover reports `opening` or `closing`.
/// A touch shows its own at once: for `travel` seconds on a row that has one
/// (a blind that never reports moving: HA shows where it is going at once),
/// else until HA reports a motion, or for 3 s. A stop, or an order HA
/// refuses, ends it at once.
///
/// A row whose covers are all missing or unavailable is grayed, says
/// « Indisponible », and its buttons do nothing.
class StoresCard extends StatefulWidget {
  const StoresCard({super.key, required this.config, required this.env});
  final CardConfig config;
  final PanelEnv env;

  @override
  State<StoresCard> createState() => _StoresCardState();
}

class _StoresCardState extends State<StoresCard> {
  /// How long a touch on a row without `travel` shows its motion when HA
  /// reports none.
  static const _settle = Duration(seconds: 3);

  // The mockup, in the frame's 432 × 428: the title's 28 px line, 12 px, then
  // the rows, 82 px tall and 10 px apart.
  static const _titleHeight = 28.0, _titleBelow = 12.0, _rowHeight = 82.0, _rowGap = 10.0;

  // Inside a row: 18 px in on the left, 13 on the right, 14 between all; the
  // name (a 23 px line), 4 px, the state (19 px).
  static const _nameHeight = 23.0, _labelHeight = 19.0, _between = 14.0;

  CardConfig get c => widget.config;
  HaStates get _states => widget.env.states;

  List<_Cover> _covers = const [];

  /// Per row, the motion its last touch set.
  List<_Local> _locals = const [];
  Listenable? _house;

  @override
  void initState() {
    super.initState();
    _covers = _Cover.of(c);
    _locals = List.generate(_covers.length, (_) => _Local());
    _listen();
  }

  @override
  void didUpdateWidget(StoresCard old) {
    super.didUpdateWidget(old);
    final covers = _Cover.of(c);
    if (listEquals(covers, _covers) && old.env.states == widget.env.states) return;
    _house?.removeListener(_onHouse);
    _forget();
    _covers = covers;
    _locals = List.generate(covers.length, (_) => _Local());
    _listen();
  }

  @override
  void dispose() {
    _forget();
    _house?.removeListener(_onHouse);
    super.dispose();
  }

  void _forget() {
    for (final l in _locals) {
      l.clear();
    }
  }

  void _listen() {
    _house = Listenable.merge([
      for (final r in _covers)
        for (final id in r.entities) _states.listen(id),
    ])..addListener(_onHouse);
  }

  List<HaState?> _members(int i) => [for (final id in _covers[i].entities) _states.get(id)];

  void _onHouse() {
    if (!mounted) return;
    setState(() {
      for (var i = 0; i < _covers.length; i++) {
        final l = _locals[i];
        // without a travel time, HA's motion governs once it reports one
        if (_covers[i].travel == null && l.motion != CoverMotion.none && _reported(_members(i)) != CoverMotion.none) {
          l.clear();
        }
      }
    });
  }

  // ---- touches ----------------------------------------------------------------

  void _press(int i, CoverMotion toward) {
    final members = _members(i);
    if (_allBroken(members)) return;
    final local = _locals[i];
    final reported = _reported(members);
    final shown = reported != CoverMotion.none ? reported : local.motion;
    final ids = [..._covers[i].entities];
    final conn = widget.env.conn;
    local.orders++;
    if (shown == toward) {
      // the lit button: a stop, and the row says what HA says at once
      setState(local.clear);
      unawaited(conn.callService('cover', 'stop_cover', {'entity_id': ids}));
      return;
    }
    final orders = local.orders;
    setState(() {
      local.clear();
      local.motion = toward;
      local.ends = Timer(_covers[i].travel ?? _settle, () {
        if (mounted) setState(local.clear);
      });
    });
    final service = toward == CoverMotion.opening ? 'open_cover' : 'close_cover';
    unawaited(
      conn.callService('cover', service, {'entity_id': ids}).then((ok) {
        // refused: no motion to show - unless touched again since
        if (ok || !mounted || local.orders != orders || !_locals.contains(local)) return;
        setState(local.clear);
      }),
    );
  }

  // ---- the page ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final p = ArdoiseScope.of(context);
    final t = L.of(context);

    final title = SizedBox(
      height: _titleHeight,
      child: Text(
        t.blindsTitle,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: ardoiseText(size: 22, weight: FontWeight.w600, color: p.text).copyWith(height: _titleHeight / 22),
      ),
    );

    final rows = LayoutBuilder(
      builder: (context, box) {
        final n = _covers.length;
        // four rows are the mockup's 82 px each; more share the height
        final each = n == 0 ? 0.0 : ((box.maxHeight - _rowGap * (n - 1)) / n).clamp(0.0, _rowHeight);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(height: _rowGap),
              SizedBox(height: each, child: _row(i, p, t)),
            ],
          ],
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        const SizedBox(height: _titleBelow),
        Expanded(child: rows),
      ],
    );
  }

  Widget _row(int i, ArdoisePalette p, Strings t) {
    final name = _covers[i].name;
    final s = coverRowState(t, _members(i), local: _locals[i].motion);
    final ink = s.broken ? p.muted : p.text;

    Widget button(CoverMotion toward) {
      final lit = s.motion == toward;
      final opens = toward == CoverMotion.opening;
      return _Button(
        key: Key('${opens ? 'up' : 'down'}-$name'),
        glyph: lit ? _Glyph.stop : (opens ? _Glyph.up : _Glyph.down),
        glyphKey: lit ? Key('stop-$name') : null,
        // amber is the button of the motion, and nothing else
        fill: lit ? p.amber : p.button,
        ink: lit ? p.onAmber : ink,
        label: '${lit ? t.coverStop : (opens ? t.coverOpen : t.coverClose)} $name',
        onTap: s.broken ? null : () => _press(i, toward),
      );
    }

    return DecoratedBox(
      key: ValueKey('cover-$name'),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 13, 0),
        child: Row(
          children: [
            _Pictogram(
              key: ValueKey('picto-$name'),
              slatsKey: ValueKey('slats-$name'),
              closed: 1 - (s.openFraction ?? 1),
              color: p.muted,
            ),
            const SizedBox(width: _between),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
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
                  Text(
                    s.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: ardoiseText(size: 16, color: p.muted).copyWith(height: _labelHeight / 16),
                  ),
                ],
              ),
            ),
            const SizedBox(width: _between),
            button(CoverMotion.opening),
            const SizedBox(width: _between),
            button(CoverMotion.closing),
          ],
        ),
      ),
    );
  }
}

/// The blind: a 30 × 38 frame, and slats over the closed part of it, from
/// the top. They follow a new position in 300 ms, by a transform alone.
class _Pictogram extends StatelessWidget {
  const _Pictogram({super.key, required this.slatsKey, required this.closed, required this.color});
  final Key slatsKey;

  /// 1 − the opening: the part of the height the slats cover.
  final double closed;
  final Color color;

  static const _follow = Duration(milliseconds: 300);

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 30,
    height: 38,
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 2),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        // outside the tween: its frames repaint the pictogram, not the page
        child: RepaintBoundary(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: closed.clamp(0.0, 1.0)),
              duration: _follow,
              builder: (context, v, slats) => Transform(
                key: slatsKey,
                alignment: Alignment.topCenter,
                transform: Matrix4.diagonal3Values(1, v, 1),
                child: slats,
              ),
              child: CustomPaint(painter: _SlatsPainter(color)),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The mockup's slats: 5 px, 2 px apart, from the top, over the whole box.
///
/// Squeezed by the transform, a slat's edges fall between pixels; drawn
/// without anti-aliasing they land on whole ones, slat or gap, as the
/// mockup's gradient does, instead of smudging into a gray block.
class _SlatsPainter extends CustomPainter {
  const _SlatsPainter(this.color);
  final Color color;

  static const _slat = 5.0, _gap = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..isAntiAlias = false;
    for (var y = 0.0; y < size.height; y += _slat + _gap) {
      final h = size.height - y < _slat ? size.height - y : _slat;
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, h), paint);
    }
  }

  @override
  bool shouldRepaint(_SlatsPainter old) => old.color != color;
}

/// ▲ or ▼: 56 px, rounded 16. No [onTap] is a button that does nothing; it
/// is drawn with a muted sign.
class _Button extends StatelessWidget {
  const _Button({
    super.key,
    required this.glyph,
    required this.glyphKey,
    required this.fill,
    required this.ink,
    required this.label,
    this.onTap,
  });
  final _Glyph glyph;
  final Key? glyphKey;
  final Color fill, ink;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // when the finger lifts, and not if it slid off to swipe
      onTap: onTap,
      child: SizedBox.square(
        dimension: 56,
        child: DecoratedBox(
          decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(16)),
          child: Center(
            child: _Stroke(glyph, ink, size: glyph == _Glyph.stop ? 20 : 24, key: glyphKey),
          ),
        ),
      ),
    ),
  );
}

/// The mockup's signs, on a 24-unit grid: the chevrons stroked 2,4 with
/// round ends, the stop a filled square.
enum _Glyph { up, down, stop }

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

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final paint = Paint()..color = color;
    switch (glyph) {
      // <rect x="6" y="6" width="12" height="12" rx="2">
      case _Glyph.stop:
        canvas.drawRRect(RRect.fromLTRBR(6, 6, 18, 18, const Radius.circular(2)), paint);
      // M6 15l6-6 6 6
      case _Glyph.up:
        canvas.drawPath(
          Path()
            ..moveTo(6, 15)
            ..lineTo(12, 9)
            ..lineTo(18, 15),
          _stroked(paint),
        );
      // M6 9l6 6 6-6
      case _Glyph.down:
        canvas.drawPath(
          Path()
            ..moveTo(6, 9)
            ..lineTo(12, 15)
            ..lineTo(18, 9),
          _stroked(paint),
        );
    }
  }

  static Paint _stroked(Paint p) => p
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  bool shouldRepaint(_StrokePainter old) => old.glyph != glyph || old.color != color;
}
