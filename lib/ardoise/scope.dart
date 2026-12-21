import 'package:flutter/widgets.dart';

import '../ha/states.dart';
import '../ui/page_scope.dart';
import 'palette.dart';

/// Day is when Home Assistant says the sun is up. Anything else - below the
/// horizon, unavailable, no `sun.sun` at all - is night: the dark palette
/// is the one that never dazzles.
bool isDay(HaState? sun) => sun?.state == 'above_horizon';

/// The palette for everything under it: [ArdoisePalette.day] while the sun
/// is up, [ArdoisePalette.night] while it is down, and an 800 ms fade from
/// one to the other when it rises or sets. The first build is the palette of
/// the moment, not a fade into it.
///
/// The fade is a one-off twice a day, and only on a page somebody can see
/// ([PageScope.active], or no pager at all); a page off screen or under the
/// screensaver changes at once.
class ArdoiseScope extends StatefulWidget {
  const ArdoiseScope({super.key, required this.states, required this.child});
  final HaStates states;
  final Widget child;

  /// The palette now, mid-fade included; [ArdoisePalette.night] with no
  /// scope above.
  static ArdoisePalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Palette>()?.palette ?? ArdoisePalette.night;

  @override
  State<ArdoiseScope> createState() => _ArdoiseScopeState();
}

class _ArdoiseScopeState extends State<ArdoiseScope> with SingleTickerProviderStateMixin {
  static const _fadeTime = Duration(milliseconds: 800);

  late ValueNotifier<HaState?> _sun;

  /// 0 is night, 1 is day.
  late final AnimationController _light;
  late final CurvedAnimation _eased;

  @override
  void initState() {
    super.initState();
    _sun = widget.states.listen('sun.sun')..addListener(_onSun);
    _light = AnimationController(vsync: this, duration: _fadeTime, value: _target);
    _eased = CurvedAnimation(parent: _light, curve: Curves.easeInOut);
  }

  double get _target => isDay(_sun.value) ? 1 : 0;

  @override
  void didUpdateWidget(ArdoiseScope old) {
    super.didUpdateWidget(old);
    if (old.states != widget.states) {
      _sun.removeListener(_onSun);
      _sun = widget.states.listen('sun.sun')..addListener(_onSun);
      // another house: its palette of the moment, as on a first build
      _light.value = _target;
    }
  }

  void _onSun() {
    if (!mounted) return;
    final target = _target;
    if (_light.value == target && !_light.isAnimating) return;
    final page = PageScope.maybeOf(context);
    if (page != null && !page.active) {
      _light.value = target;
    } else if (target == 1) {
      _light.forward();
    } else {
      _light.reverse();
    }
  }

  @override
  void dispose() {
    _sun.removeListener(_onSun);
    _eased.dispose();
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _eased,
    builder: (context, child) => _Palette(
      palette: ArdoisePalette.lerp(ArdoisePalette.night, ArdoisePalette.day, _eased.value),
      child: child!,
    ),
    child: widget.child,
  );
}

class _Palette extends InheritedWidget {
  const _Palette({required this.palette, required super.child});
  final ArdoisePalette palette;

  @override
  bool updateShouldNotify(_Palette old) => palette != old.palette;
}
