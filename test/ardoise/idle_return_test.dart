import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/idle_return.dart';

void main() {
  test('back home after 60 s without a touch, never from home', () {
    fakeAsync((a) {
      final went = <int>[];
      final r = IdleReturn(after: ardoiseIdle, home: 0, goHome: went.add);
      r.shown(2);
      a.elapse(const Duration(seconds: 59));
      expect(went, isEmpty);
      r.touched();
      a.elapse(const Duration(seconds: 59));
      expect(went, isEmpty);
      a.elapse(const Duration(seconds: 2));
      expect(went, [0]);
      r.shown(0);
      a.elapse(const Duration(minutes: 5));
      expect(went, [0]);
      r.dispose();
    });
  });

  test('a replacement started away from home still returns', () {
    fakeAsync((a) {
      final went = <int>[];
      final old = IdleReturn(after: ardoiseIdle, home: 0, goHome: went.add)
        ..shown(2);
      old.dispose();
      final r = IdleReturn(
        after: ardoiseIdle,
        home: 0,
        goHome: went.add,
        page: 2,
      );
      a.elapse(const Duration(seconds: 61));
      expect(went, [0]);
      r.dispose();
    });
  });
}
