import 'dart:io';

import 'package:debt_ridder/version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('appVersion matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*([\d.]+)\+', multiLine: true).firstMatch(pubspec);
    expect(match?.group(1), appVersion);
  });
}
