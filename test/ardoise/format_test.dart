import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/ardoise/format.dart';
import 'package:nspanel_app/l10n/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('French numbers', () {
    expect(degrees(-2.4), '−2°');
    expect(degrees(-0.4), '0°');
    expect(degrees(19, decimals: 1), '19,0°');
    expect(degrees(19.64, decimals: 1), '19,6°');
    expect(degrees(null), '–');
    expect(percent(65), '65\u00a0%');
    expect(clockText(DateTime(2026, 12, 15, 8, 5)), '08:05');
    expect(dateLine(Strings.fr, DateTime(2026, 12, 15)), 'Mardi 15 décembre');
  });

  test('the minus is U+2212, and a rounded-away minus is dropped', () {
    expect(degrees(-6), '\u22126°');
    expect(degrees(-0.04, decimals: 1), '0,0°');
    expect(degrees(-0.06, decimals: 1), '\u22120,1°');
    expect(degrees(0), '0°');
    expect(degrees(double.nan), '–');
    expect(degrees(double.infinity), '–');
    expect(percent(0), '0\u00a0%');
    expect(percent(100), '100\u00a0%');
    expect(clockText(DateTime(2026, 12, 15, 21, 47)), '21:47');
    expect(clockText(DateTime(2026, 12, 15)), '00:00');
    expect(dateLine(Strings.fr, DateTime(2026, 12, 1)), 'Mardi 1er décembre');
  });

  test('Ardoise font is bundled', () async {
    for (final w in ['ExtraLight', 'Regular', 'SemiBold', 'Bold']) {
      expect((await rootBundle.load('assets/fonts/AlbertSans-$w.ttf')).lengthInBytes, greaterThan(10000));
    }
  });
}
