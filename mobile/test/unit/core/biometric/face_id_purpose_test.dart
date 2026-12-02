import "dart:io";

import "package:flutter_test/flutter_test.dart";

/// iOS refuses to present a Face ID challenge unless the app's Info.plist
/// carries `NSFaceIDUsageDescription`; `local_auth` then fails the biometric
/// resume gate (the gate itself is unit-tested in `biometric_gate_test.dart`).
/// This is a source-level assertion: no device or simulator Face ID is used.
void main() {
  final root = Directory.current.path;

  String readInfoPlist() {
    final file = File("$root/ios/Runner/Info.plist");
    expect(
      file.existsSync(),
      isTrue,
      reason: "iOS Info.plist is missing",
    );
    return file.readAsStringSync();
  }

  test("Info.plist declares a usable NSFaceIDUsageDescription", () {
    final plist = readInfoPlist();
    const key = "<key>NSFaceIDUsageDescription</key>";

    expect(
      plist.contains(key),
      isTrue,
      reason: "NSFaceIDUsageDescription is required for the Face ID gate",
    );

    // The key must be followed by a non-empty string value, not an empty
    // string or an unexpanded build setting.
    final after = plist.substring(plist.indexOf(key) + key.length);
    final match = RegExp(r"^\s*<string>(.+?)</string>", dotAll: true)
        .firstMatch(after);
    expect(
      match,
      isNotNull,
      reason: "NSFaceIDUsageDescription has no string value",
    );
    final value = match!.group(1)!.trim();
    expect(value.length, greaterThan(10),
        reason: "Face ID purpose string is too short to be user-facing");
    expect(value.contains("\$("), isFalse,
        reason: "Face ID purpose string must not be a build-setting placeholder");
  });
}
