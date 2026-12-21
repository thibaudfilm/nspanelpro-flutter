import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/l10n/strings.dart';
import 'package:nspanel_app/ui/page_scope.dart';
import 'package:nspanel_app/util/text_scale.dart';

import '../connection_test.dart' show st;
import 'harness.dart';

// The harness is what every Ardoise card test stands on: these hold it to
// what it promises.
void main() {
  testWidgets('a 480 × 480 panel, in French, on the page that is showing', (t) async {
    late BuildContext ctx;
    final (_, env) = await mountArdoise(t, {'sun.sun': st('sun.sun', 'above_horizon')}, (env) {
      return Builder(builder: (c) {
        ctx = c;
        return const SizedBox.expand();
      });
    });
    expect(t.view.physicalSize, const Size(480, 480));
    expect(t.view.devicePixelRatio, 1);
    expect(L.of(ctx).lang, Lang.fr);
    expect(PageScope.maybeOf(ctx)!.active, isTrue);
    expect(MediaQuery.textScalerOf(ctx), TextScaler.noScaling);
    expect(env.states.get('sun.sun')?.state, 'above_horizon');
  });

  testWidgets('active: false is the screensaver up; textScale is the panel text size', (t) async {
    late BuildContext ctx;
    await mountArdoise(t, {}, (env) {
      return Builder(builder: (c) {
        ctx = c;
        return const SizedBox.expand();
      });
    }, active: false, textScale: 1.4);
    expect(PageScope.maybeOf(ctx)!.active, isFalse);
    expect(MediaQuery.textScalerOf(ctx), const PanelTextScaler(1.4));
  });

  testWidgets('serviceCalls: what the panel asked HA to do, in order', (t) async {
    final (fake, env) = await mountArdoise(t, {'script.goodnight': st('script.goodnight', 'off')}, (_) => const SizedBox());
    expect(serviceCalls(fake), isEmpty);
    await env.conn.callService('script', 'turn_on', {'entity_id': 'script.goodnight'});
    await env.conn.callService('input_boolean', 'toggle', {'entity_id': 'input_boolean.away'});
    final calls = serviceCalls(fake);
    expect([for (final c in calls) '${c['domain']}.${c['service']}'], ['script.turn_on', 'input_boolean.toggle']);
    expect(calls.first['service_data'], {'entity_id': 'script.goodnight'});
    // get_states, subscribe_events and the rest are not service calls
    expect(fake.sent.length, greaterThan(calls.length));
  });
}
