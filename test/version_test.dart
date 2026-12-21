import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nspanel_app/app.dart';

void main() {
  test('appVersion matches the version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match =
        RegExp(r'^version:\s*([^\s+]+)', multiLine: true).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'no version: line in pubspec.yaml');
    expect(appVersion, match!.group(1));
  });
}
