import 'package:flutter/widgets.dart';

import '../config/dashboard.dart';
import 'palette.dart';
import 'scope.dart';

/// The Ardoise cards, as [cardType] gives them, `custom:` left off. The
/// registry (`buildArdoiseCard`) draws these and no other.
const ardoiseAccueil = 'ardoise-accueil-card',
    ardoiseLumiere = 'ardoise-lumiere-card',
    ardoiseChauffage = 'ardoise-chauffage-card',
    ardoiseStores = 'ardoise-stores-card';
const ardoiseCardTypes = {ardoiseAccueil, ardoiseLumiere, ardoiseChauffage, ardoiseStores};

/// A page that is one Ardoise card ([ardoiseCardTypes]) and nothing else.
/// The card is the whole page: the pager gives it no margin
/// (`PanelPager.bleed`), and it draws its own background and page dots
/// ([ArdoiseFrame]). A misspelt `ardoise-*` is an ordinary page, its gap
/// saying what it cannot draw, and does not turn on the idle return.
bool isArdoisePage(PanelPage p) => p.cards.length == 1 && ardoiseCardTypes.contains(cardType(p.cards.first));

/// Where an Ardoise page sits in the pager, for its dots: [index] of [count]
/// (-1 for the warm-up's hidden copy, which lights none).
class ArdoisePageInfo extends InheritedWidget {
  const ArdoisePageInfo({super.key, required this.index, required this.count, required super.child});
  final int index;
  final int count;

  static ArdoisePageInfo? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ArdoisePageInfo>();

  @override
  bool updateShouldNotify(ArdoisePageInfo old) => index != old.index || count != old.count;
}

/// An Ardoise page around its card: the background on all 480 × 480, the
/// mockup's margins, and the page dots in the bottom strip.
///
/// The card gets the panel minus 24 px on three sides and the bottom
/// [safeStrip]: nothing to touch there, it is where adb swipes (y = 470).
/// Text inside is never scaled: these pages are laid out to the pixel, and
/// the panel's text size setting is for the cards that flow.
class ArdoiseFrame extends StatelessWidget {
  const ArdoiseFrame({super.key, required this.child});
  final Widget child;

  /// The panel, and what an Ardoise card is laid out for.
  static const side = 480.0;

  /// The mockup's inner margin on Lumière, Chauffage and Stores. Accueil's
  /// is 30 px: that card insets its own content the extra 6.
  static const margin = 24.0;

  /// The bottom strip: the dots, and no controls.
  static const safeStrip = 28.0;

  /// The mockup's dots: 6 px tall, 8 px apart, 18 px above the bottom edge;
  /// this page's an 18 px bar, the others 6 px round.
  static const dotSize = 6.0, dotWide = 18.0, dotGap = 8.0, dotsBottom = 18.0;

  @override
  Widget build(BuildContext context) {
    final p = ArdoiseScope.of(context);
    final info = ArdoisePageInfo.maybeOf(context);
    return MediaQuery.withNoTextScaling(
      // the parent's size (480 × 480 on a bleed page), and 480 where the
      // parent sets no bound - an Ardoise card inside a stack of cards
      child: ConstrainedBox(
        constraints: BoxConstraints.loose(const Size.square(side)),
        child: SizedBox.expand(
          child: ColoredBox(
            color: p.background,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(margin, margin, margin, safeStrip),
                    child: DefaultTextStyle(
                      style: ardoiseText(size: 16, color: p.text),
                      child: child,
                    ),
                  ),
                ),
                if (info != null && info.count > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: dotsBottom,
                    child: IgnorePointer(child: _Dots(index: info.index, count: info.count, palette: p)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.index, required this.count, required this.palette});
  final int index, count;
  final ArdoisePalette palette;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (var i = 0; i < count; i++) ...[
        if (i > 0) const SizedBox(width: ArdoiseFrame.dotGap),
        Container(
          key: Key('ardoise-dot-$i'),
          width: i == index ? ArdoiseFrame.dotWide : ArdoiseFrame.dotSize,
          height: ArdoiseFrame.dotSize,
          decoration: BoxDecoration(
            color: i == index ? palette.text : palette.dot,
            borderRadius: BorderRadius.circular(ArdoiseFrame.dotSize / 2),
          ),
        ),
      ],
    ],
  );
}
