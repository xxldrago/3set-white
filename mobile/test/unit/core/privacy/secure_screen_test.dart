import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobile/core/privacy/secure_screen.dart";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(secureScreenChannel);
  late List<String> calls;

  void recordCalls() {
    calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      final arguments = call.arguments as Map<Object?, Object?>?;
      calls.add("${call.method}:${arguments?["enabled"]}");
      return null;
    });
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets("sets the flag while mounted and clears it afterwards", (
    tester,
  ) async {
    recordCalls();

    await tester.pumpWidget(
      const MaterialApp(home: SecureScreen(child: Text("subscription"))),
    );
    await tester.pump();
    expect(calls, <String>["setSecure:true"]);

    await tester.pumpWidget(const MaterialApp(home: Text("plain")));
    await tester.pump();
    expect(calls, <String>["setSecure:true", "setSecure:false"]);
  });

  testWidgets("keeps the flag while another guarded screen is mounted", (
    tester,
  ) async {
    recordCalls();

    Widget stack({required bool payment}) => MaterialApp(
          home: Stack(
            children: <Widget>[
              const SecureScreen(key: ValueKey("shop"), child: Text("shop")),
              if (payment)
                const SecureScreen(
                  key: ValueKey("payment"),
                  child: Text("payment"),
                ),
            ],
          ),
        );

    await tester.pumpWidget(stack(payment: true));
    await tester.pump();
    expect(calls, <String>["setSecure:true"]);
    expect(secureScreenActiveCount, 2);

    // Closing the payment page must not expose the shop underneath it.
    await tester.pumpWidget(stack(payment: false));
    await tester.pump();
    expect(calls, <String>["setSecure:true"]);
    expect(secureScreenActiveCount, 1);

    await tester.pumpWidget(const MaterialApp(home: Text("plain")));
    await tester.pump();
    expect(calls, <String>["setSecure:true", "setSecure:false"]);
    expect(secureScreenActiveCount, 0);
  });

  testWidgets("does not fail when the platform has no handler", (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);

    await tester.pumpWidget(
      const MaterialApp(home: SecureScreen(child: Text("subscription"))),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
