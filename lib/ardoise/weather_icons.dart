import 'package:flutter/widgets.dart';

/// The five drawings the Ardoise home page has for the weather (the mockup's
/// « Icônes météo » board), each by day and at night.
enum WeatherGlyph { clear, partlyCloudy, cloudy, rain, snow }

/// The drawing for one of Home Assistant's 15 weather conditions; null for a
/// state that is not one (`unavailable`, `unknown`).
WeatherGlyph? weatherGlyph(String condition) => switch (condition) {
  'sunny' || 'clear-night' => WeatherGlyph.clear,
  'partlycloudy' || 'windy' => WeatherGlyph.partlyCloudy,
  'cloudy' || 'fog' || 'windy-variant' || 'exceptional' => WeatherGlyph.cloudy,
  'rainy' || 'pouring' || 'lightning' || 'lightning-rainy' || 'hail' => WeatherGlyph.rain,
  'snowy' || 'snowy-rainy' => WeatherGlyph.snow,
  _ => null,
};

/// The board's weather icon, [size] px square: by day the sun, at [night] the
/// moon and its stars, and the board's colours for the background each goes
/// on (the day palette's light one, the night palette's dark one).
///
/// Every part (rays, disc, cloud, drop, flake, moon, star) is its own layer,
/// painted once and then only turned, moved or faded, as the board's SVG
/// animations do it: the rays turn once in 40 s, clouds drift, drops fall,
/// flakes float, stars twinkle. All of it runs on one clock, and only while
/// [animate] is true: false stops it where it is, so no frame is asked for.
class AnimatedWeatherIcon extends StatefulWidget {
  const AnimatedWeatherIcon({
    super.key,
    required this.glyph,
    required this.night,
    required this.animate,
    this.size = 120,
  });

  final WeatherGlyph glyph;
  final bool night;
  final bool animate;

  /// The side of the square; the board's 96-unit drawing, strokes included,
  /// is scaled to it.
  final double size;

  @override
  State<AnimatedWeatherIcon> createState() => _AnimatedWeatherIconState();
}

class _AnimatedWeatherIconState extends State<AnimatedWeatherIcon> with SingleTickerProviderStateMixin {
  /// 0 → 1 once per [_loop] ms, a whole number of every motion's period, so
  /// each one comes round to where it started when the clock does.
  late final _clock = AnimationController(vsync: this);
  int _loop = 0;
  List<Widget> _parts = const [];

  @override
  void initState() {
    super.initState();
    _setUp();
    _run();
  }

  @override
  void didUpdateWidget(AnimatedWeatherIcon old) {
    super.didUpdateWidget(old);
    if (old.glyph != widget.glyph || old.night != widget.night) _setUp();
    _run();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _setUp() {
    final layers = _layers(widget.glyph, night: widget.night);
    final loop = layers.expand((l) => [?l.turn?.ms, ?l.loop?.ms]).fold(1, _lcm);
    if (loop != _loop) {
      _loop = loop;
      _clock.duration = Duration(milliseconds: loop);
      // a running clock keeps the period it was started with
      if (_clock.isAnimating) _clock.repeat();
    }
    _parts = [for (final l in layers) _part(l)];
  }

  void _run() {
    if (!widget.animate) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  /// One layer: its drawing in its own repaint boundary, inside the
  /// transitions that move it.
  Widget _part(_Layer l) {
    Widget part = RepaintBoundary(
      child: CustomPaint(painter: _Painter(l.art, _colour(l.ink, night: widget.night))),
    );
    if (l.turn case final turn?) {
      part = RotationTransition(
        turns: _Phase(_clock, _loop, turn.ms, 0, (p) => p),
        alignment: FractionalOffset(turn.cx / _side, turn.cy / _side),
        child: part,
      );
    }
    if (l.loop case final loop?) {
      if (loop.moves case final moves?) {
        part = SlideTransition(
          position: _Phase(_clock, _loop, loop.ms, loop.begin, (p) => _key(moves, p, _lerpOffset) / _side),
          child: part,
        );
      }
      if (loop.opacities case final opacities?) {
        part = FadeTransition(
          opacity: _Phase(_clock, _loop, loop.ms, loop.begin, (p) => _key(opacities, p, _lerp)),
          child: part,
        );
      }
    }
    return part;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: widget.size,
      // every layer the whole square; a plain alignment needs no Directionality
      child: Stack(alignment: Alignment.center, fit: StackFit.expand, children: _parts),
    ),
  );
}

int _gcd(int a, int b) => b == 0 ? a : _gcd(b, a % b);
int _lcm(int a, int b) => a ~/ _gcd(a, b) * b;

double _lerp(double a, double b, double t) => a + (b - a) * t;
Offset _lerpOffset(Offset a, Offset b, double t) => Offset.lerp(a, b, t)!;

/// [values] evenly spaced over the period and met in straight lines, as SVG
/// `values` are; [phase] is 0 → 1 over the period.
T _key<T>(List<T> values, double phase, T Function(T a, T b, double t) lerp) {
  final x = phase * (values.length - 1);
  final i = x.floor().clamp(0, values.length - 2);
  return lerp(values[i], values[i + 1], x - i);
}

/// A motion of [period] ms that starts [begin] ms late, read off [parent],
/// which runs 0 → 1 once per [loop] ms. It is the motion going on forever
/// already, so a late start is a phase, not a wait.
class _Phase<T> extends Animation<T> with AnimationWithParentMixin<double> {
  _Phase(this.parent, this.loop, this.period, this.begin, this.at);

  @override
  final Animation<double> parent;
  final int loop, period, begin;
  final T Function(double phase) at;

  @override
  T get value => at(((parent.value * loop - begin) / period) % 1.0);
}

/// The board's viewBox is 96 units square.
const _side = 96.0;

/// Which of the board's colours a layer is drawn in.
enum _Ink { sun, ray, cloud, cloudBack, drop, flake, moon, star }

/// The board's colours: `sombre` (the dark background, where the moon is) at
/// [night], the light one by day. The board has all eight in both, though
/// the sun is only drawn by day and the moon and stars only at night.
Color _colour(_Ink ink, {required bool night}) => Color(
  night
      ? switch (ink) {
          _Ink.sun => 0xFFF2B24C,
          _Ink.ray => 0xFFF2B24C,
          _Ink.cloud => 0xFFDCE4EB,
          _Ink.cloudBack => 0xFF7D8C9B,
          _Ink.drop => 0xFF7FB4E3,
          _Ink.flake => 0xFFFFFFFF,
          _Ink.moon => 0xFFF4E6B8,
          _Ink.star => 0xFFFFFFFF,
        }
      : switch (ink) {
          _Ink.sun => 0xFFF0A92E,
          _Ink.ray => 0xFFD98A12,
          _Ink.cloud => 0xFF8E9DAC,
          _Ink.cloudBack => 0xFF6E7E8E,
          _Ink.drop => 0xFF3D7DB8,
          _Ink.flake => 0xFF6E8296,
          _Ink.moon => 0xFFC9A646,
          _Ink.star => 0xFF8796A5,
        },
);

/// One part of an icon: what it draws, in which ink, and how it moves.
class _Layer {
  const _Layer(this.art, this.ink, {this.turn, this.loop});
  final _Art art;
  final _Ink ink;
  final _Turn? turn;
  final _Loop? loop;
}

/// A whole turn every [ms] around ([cx], [cy]): the board's `rotate` from 0
/// to 360.
class _Turn {
  const _Turn(this.ms, this.cx, this.cy);
  final int ms;
  final double cx, cy;
}

/// The board's `values` animations over [ms], starting [begin] ms late:
/// [moves] are translations in board units, [opacities] what they say.
class _Loop {
  const _Loop(this.ms, {this.begin = 0, this.moves, this.opacities});
  final int ms, begin;
  final List<Offset>? moves;
  final List<double>? opacities;
}

/// Paints [art], in board units scaled to the layer's size, once: only a new
/// drawing or a new colour paints it again.
class _Painter extends CustomPainter {
  const _Painter(this.art, this.color);
  final _Art art;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.shortestSide / _side);
    art.paint(canvas, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Painter old) => old.art != art || old.color != color;
}

/// A drawing, in the board's units.
sealed class _Art {
  const _Art();
  void paint(Canvas canvas, Paint paint);
}

/// Round-capped lines [width] wide: x1, y1, x2, y2 for each, one after the
/// other.
final class _Lines extends _Art {
  const _Lines(this.width, this.xy);
  final double width;
  final List<double> xy;

  @override
  void paint(Canvas canvas, Paint paint) {
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < xy.length; i += 4) {
      canvas.drawLine(Offset(xy[i], xy[i + 1]), Offset(xy[i + 2], xy[i + 3]), paint);
    }
  }
}

/// Discs (cx, cy, r for each) and boxes (x, y, w, h), filled as one shape,
/// [dy] lower.
final class _Fill extends _Art {
  const _Fill({this.discs = const [], this.boxes = const [], this.dy = 0});
  final List<double> discs, boxes;
  final double dy;

  @override
  void paint(Canvas canvas, Paint paint) {
    final path = Path();
    for (var i = 0; i < discs.length; i += 3) {
      path.addOval(Rect.fromCircle(center: Offset(discs[i], discs[i + 1] + dy), radius: discs[i + 2]));
    }
    for (var i = 0; i < boxes.length; i += 4) {
      path.addRect(Rect.fromLTWH(boxes[i], boxes[i + 1] + dy, boxes[i + 2], boxes[i + 3]));
    }
    canvas.drawPath(path, paint);
  }
}

/// The board's crescent: `M x0 y0 A r r 0 0 1 x1 y1 a r r 0 1 0 (back) z`,
/// the bite's short arc and then the moon's long one.
final class _Moon extends _Art {
  const _Moon(this.x0, this.y0, this.x1, this.y1, this.r);
  final double x0, y0, x1, y1, r;

  @override
  void paint(Canvas canvas, Paint paint) {
    final radius = Radius.circular(r);
    final path = Path()
      ..moveTo(x0, y0)
      ..arcToPoint(Offset(x1, y1), radius: radius)
      ..arcToPoint(Offset(x0, y0), radius: radius, largeArc: true, clockwise: false)
      ..close();
    canvas.drawPath(path, paint);
  }
}

// The board's shapes, verbatim.

const _rays = _Lines(5, [
  48, 21, 48, 12, 48, 75, 48, 84, //
  21, 48, 12, 48, 75, 48, 84, 48,
  67.1, 28.9, 73.5, 22.5, 28.9, 28.9, 22.5, 22.5,
  67.1, 67.1, 73.5, 73.5, 28.9, 67.1, 22.5, 73.5,
]);
const _sun = _Fill(discs: [48, 48, 19]);

/// The sun behind a cloud: smaller, up and to the left.
const _smallRays = _Lines(4, [
  38, 18, 38, 11, 38, 58, 38, 65, //
  18, 38, 11, 38, 58, 38, 65, 38,
  52.1, 23.9, 57.1, 18.9, 23.9, 23.9, 18.9, 18.9,
  52.1, 52.1, 57.1, 57.1, 23.9, 52.1, 18.9, 57.1,
]);
const _smallSun = _Fill(discs: [38, 38, 14]);

const _moon = _Moon(78, 56.2, 40.2, 18.4, 28.8);
const _smallMoon = _Moon(58, 38.8, 32.8, 13.6, 19.2);

const _cloud = _Fill(discs: [40, 70, 12, 57, 61, 17, 73, 71, 11], boxes: [40, 66, 33, 16]);

/// The cloud that drops fall from and flakes float under: 16 units higher.
const _highCloud = _Fill(discs: [40, 70, 12, 57, 61, 17, 73, 71, 11], boxes: [40, 66, 33, 16], dy: -16);
const _backCloud = _Fill(discs: [30, 50, 10, 45, 42, 14, 59, 51, 9], boxes: [30, 47, 29, 13]);

// The board's motions.

const _sunTurn = _Turn(40000, 48, 48);
const _smallSunTurn = _Turn(40000, 38, 38);
const _drift = _Loop(8000, moves: [Offset(-3, 0), Offset(4, 0), Offset(-3, 0)]);
const _backDrift = _Loop(11000, moves: [Offset.zero, Offset(-4, 0), Offset.zero]);

const _twinkle = [.2, 1.0, .2];
_Layer _star(double cx, double cy, double r, int begin) =>
    _Layer(_Fill(discs: [cx, cy, r]), _Ink.star, loop: _Loop(3200, begin: begin, opacities: _twinkle));

const _fall = [Offset(0, -6), Offset(0, 10)];
const _blink = [0.0, 1.0, 0.0];
_Layer _drop(double x1, double y1, double x2, double y2, int begin) => _Layer(
  _Lines(4, [x1, y1, x2, y2]),
  _Ink.drop,
  loop: _Loop(1200, begin: begin, moves: _fall, opacities: _blink),
);

_Layer _flake(double cx, double cy, double sway, int begin) => _Layer(
  _Fill(discs: [cx, cy, 3.4]),
  _Ink.flake,
  loop: _Loop(2800, begin: begin, moves: [const Offset(0, -6), Offset(sway, 4), Offset(-sway / 2, 14)], opacities: _blink),
);

/// The board's layers for [glyph], back to front.
List<_Layer> _layers(WeatherGlyph glyph, {required bool night}) => switch (glyph) {
  WeatherGlyph.clear when !night => const [
    _Layer(_rays, _Ink.ray, turn: _sunTurn),
    _Layer(_sun, _Ink.sun),
  ],
  WeatherGlyph.clear => [
    const _Layer(_moon, _Ink.moon),
    _star(76, 16, 3, 0),
    _star(88, 34, 2, 1100),
    _star(60, 9, 2, 2100),
  ],
  WeatherGlyph.partlyCloudy when !night => const [
    _Layer(_smallRays, _Ink.ray, turn: _smallSunTurn),
    _Layer(_smallSun, _Ink.sun),
    _Layer(_cloud, _Ink.cloud, loop: _drift),
  ],
  WeatherGlyph.partlyCloudy => [
    const _Layer(_smallMoon, _Ink.moon),
    _star(68, 12, 2.5, 0),
    const _Layer(_cloud, _Ink.cloud, loop: _drift),
  ],
  WeatherGlyph.cloudy => const [
    _Layer(_backCloud, _Ink.cloudBack, loop: _backDrift),
    _Layer(_cloud, _Ink.cloud, loop: _drift),
  ],
  WeatherGlyph.rain => [
    _drop(40, 70, 37, 78, 0),
    _drop(55, 72, 52, 80, 400),
    _drop(70, 70, 67, 78, 800),
    const _Layer(_highCloud, _Ink.cloud),
  ],
  WeatherGlyph.snow => [
    _flake(40, 72, 2, 0),
    _flake(56, 74, -2, 900),
    _flake(71, 72, 2, 1800),
    const _Layer(_highCloud, _Ink.cloud),
  ],
};
