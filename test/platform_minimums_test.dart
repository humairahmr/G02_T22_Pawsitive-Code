import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// NF05: the oldest Android and iOS versions the app supports. These must
/// match the README and the SRS. Firebase needs at least API 24 and iOS 15.
const supportedAndroidApi = 24;
const supportedIos = '15.0';

void main() {
  test('Android minSdk is pinned to the supported API level', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final match = RegExp(
      r'^\s*minSdk\s*=\s*(\S+)',
      multiLine: true,
    ).firstMatch(gradle);

    expect(match, isNotNull, reason: 'minSdk is missing');
    expect(match!.group(1), '$supportedAndroidApi');
  });

  test('every iOS build configuration targets the supported version', () {
    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    final targets = RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);')
        .allMatches(project)
        .map((m) => m.group(1))
        .toSet();

    expect(targets, {supportedIos});
  });

  test('the README states the same minimum versions', () {
    final readme = File('README.md').readAsStringSync();

    expect(readme, contains('Android 7.0 (API $supportedAndroidApi)'));
    expect(readme, contains('iOS $supportedIos or newer'));
  });
}
