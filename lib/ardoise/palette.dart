import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Ardoise's colours: [night] while the sun is down, [day] while it is up
/// (see `ArdoiseScope`). Amber is the one accent, for what is on or away;
/// [amberText] is amber dark enough to read as text on the day background.
@immutable
class ArdoisePalette {
  const ArdoisePalette({
    required this.background,
    required this.surface,
    required this.button,
    required this.text,
    required this.muted,
    required this.amber,
    required this.onAmber,
    required this.amberText,
    required this.dot,
  });

  /// The page itself.
  final Color background;

  /// A card or a tile on the page.
  final Color surface;

  /// A round button inside a tile.
  final Color button;
  final Color text;
  final Color muted;
  final Color amber;

  /// Text and icons on an amber fill.
  final Color onAmber;
  final Color amberText;

  /// A page dot that is not this page's.
  final Color dot;

  static const night = ArdoisePalette(
    background: Color(0xFF17212B),
    surface: Color(0xFF233343),
    button: Color(0xFF314354),
    text: Color(0xFFEEF2F5),
    muted: Color(0xFFA3B0BD),
    amber: Color(0xFFF2B24C),
    onAmber: Color(0xFF1F1607),
    amberText: Color(0xFFF2B24C),
    dot: Color(0xFF3C4B5A),
  );

  static const day = ArdoisePalette(
    background: Color(0xFFE8EDF1),
    surface: Color(0xFFFFFFFF),
    button: Color(0xFFE3E9EE),
    text: Color(0xFF17212B),
    muted: Color(0xFF55626E),
    amber: Color(0xFFF2B24C),
    onAmber: Color(0xFF1F1607),
    amberText: Color(0xFF8A5A00),
    dot: Color(0xFFB4BFC9),
  );

  /// [a] at 0, [b] at 1, every colour mixed in between.
  static ArdoisePalette lerp(ArdoisePalette a, ArdoisePalette b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    Color mix(Color x, Color y) => Color.lerp(x, y, t)!;
    return ArdoisePalette(
      background: mix(a.background, b.background),
      surface: mix(a.surface, b.surface),
      button: mix(a.button, b.button),
      text: mix(a.text, b.text),
      muted: mix(a.muted, b.muted),
      amber: mix(a.amber, b.amber),
      onAmber: mix(a.onAmber, b.onAmber),
      amberText: mix(a.amberText, b.amberText),
      dot: mix(a.dot, b.dot),
    );
  }

  List<Color> get _all => [background, surface, button, text, muted, amber, onAmber, amberText, dot];

  @override
  bool operator ==(Object other) =>
      other is ArdoisePalette && listEquals(other._all, _all);

  @override
  int get hashCode => Object.hashAll(_all);
}

/// Ardoise's type: Albert Sans, bundled at 200 (the clock), 400 (text), 600
/// and 700 (titles), with tabular figures asked for. Albert Sans as Google
/// Fonts ships it has no `tnum`, so its figures stay proportional all the
/// same: a number that ticks (the clock) has to be laid out so its width
/// changing does not move what is next to it.
///
/// A line given its own `height` shares what it adds to (or takes from) the
/// font's evenly above and below, as the mockup's CSS `line-height` does;
/// Flutter's default shares it in proportion to ascent and descent, which
/// set the 124 px clock 7 px higher than the mockup.
TextStyle ardoiseText({
  required double size,
  FontWeight weight = FontWeight.w400,
  required Color color,
}) => TextStyle(
  fontFamily: 'AlbertSans',
  fontSize: size,
  fontWeight: weight,
  color: color,
  fontFeatures: const [FontFeature.tabularFigures()],
  leadingDistribution: TextLeadingDistribution.even,
);
