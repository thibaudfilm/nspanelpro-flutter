import 'dart:async';

/// How long an Ardoise dashboard waits without a touch before it goes back
/// to its home page.
const ardoiseIdle = Duration(seconds: 60);

/// One timer, restarted by every touch and every page change. When it fires
/// on a page other than [home] it calls [goHome]; from home it does nothing.
class IdleReturn {
  IdleReturn({required this.after, required this.home, required this.goHome});

  final Duration after;
  final int home;
  final void Function(int page) goHome;

  Timer? _timer;
  late int _page = home;

  void touched() => _arm();

  void shown(int page) {
    _page = page;
    _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer(after, () {
      if (_page != home) goHome(home);
    });
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
