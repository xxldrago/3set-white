// 23.4 / WR-01 / UI blocker 1: the battery row must be a real user-initiated
// call site for the single-shot requester. No platform channel, OS dialog,
// native tunnel or kill-switch code is touched — only an injected caller that
// returns one of the four stable codes.
import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobile/app/theme.dart";
import "package:mobile/core/settings/battery_optimization.dart";
import "package:mobile/features/profile/profile_sheet.dart"
    show BatteryOptimizationRow;

Widget _rowApp(BatteryOptimizationCaller caller) {
  return ProviderScope(
    overrides: [
      batteryOptimizationCallerProvider.overrideWithValue(caller),
    ],
    child: MaterialApp(
      theme: AppTheme.dark,
      home: const Scaffold(body: BatteryOptimizationRow()),
    ),
  );
}

void main() {
  testWidgets("shows frozen title, explanation and initial status before any tap", (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(_rowApp(() async {
      calls++;
      return batteryRequested;
    }));
    await tester.pumpAndSettle();

    expect(find.text(batteryOptimizationTitle), findsOneWidget);
    expect(find.text(batteryOptimizationExplanation), findsOneWidget);
    expect(find.text(batteryStatusInitial), findsOneWidget);
    expect(find.text("Разрешить"), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets("one tap invokes the requester once and renders the stable status", (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(_rowApp(() async {
      calls++;
      return batteryRequested;
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.text("Разрешить"));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.text(batteryStatusRequested), findsOneWidget);
    // A second tap cannot stack an OS dialog (the requester's own guard).
    await tester.tap(find.text("Разрешить"));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text(batteryStatusAlreadyRequested), findsOneWidget);
  });

  testWidgets("granted maps to fixed RU copy only", (
    tester,
  ) async {
    await tester.pumpWidget(_rowApp(() async => batteryGranted));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Разрешить"));
    await tester.pumpAndSettle();
    expect(find.text(batteryStatusGranted), findsOneWidget);
    expect(find.textContaining("granted"), findsNothing);
  });

  testWidgets("a raw platform result fails closed and never reaches UI", (
    tester,
  ) async {
    await tester.pumpWidget(
      _rowApp(() async => "java.lang.IllegalStateException: SECRET"),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text("Разрешить"));
    await tester.pumpAndSettle();
    expect(find.text(batteryStatusUnavailable), findsOneWidget);
    expect(find.textContaining("SECRET"), findsNothing);
    expect(find.textContaining("java.lang"), findsNothing);
  });

  test("status mapping fails closed for every unknown code", () {
    expect(batteryStatusText(batteryGranted), batteryStatusGranted);
    expect(batteryStatusText(batteryRequested), batteryStatusRequested);
    expect(batteryStatusText(batteryAlreadyRequested),
        batteryStatusAlreadyRequested);
    expect(batteryStatusText(batteryUnavailable), batteryStatusUnavailable);
    expect(batteryStatusText("raw:token=abc"), batteryStatusUnavailable);
  });
}
