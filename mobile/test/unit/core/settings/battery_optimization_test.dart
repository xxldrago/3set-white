// 23.4 / T-23-09: the additive battery request seam is tested with injected
// callers — no platform channel, OS dialog, native tunnel or kill-switch code
// is touched. Asserts one call, fixed account-free copy, the single-shot guard
// (including a concurrent second call) and zero sensitive-value leakage.
import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";

import "package:mobile/core/settings/battery_optimization.dart";

void main() {
  group("battery optimization requester", () {
    late List<String> calls;

    setUp(() {
      calls = <String>[];
    });

    ProviderContainer buildContainer({
      required BatteryOptimizationCaller caller,
    }) {
      return ProviderContainer(
        overrides: [
          batteryOptimizationCallerProvider.overrideWithValue(caller),
        ],
      );
    }

    test("invokes the channel caller exactly once and suppresses a second call",
        () async {
      final container = buildContainer(
        caller: () async {
          calls.add("call");
          return batteryRequested;
        },
      );
      addTearDown(container.dispose);

      final requester = container.read(batteryOptimizationRequesterProvider);
      expect(requester.hasRequested, isFalse);

      expect(await requester.request(), batteryRequested);
      // A repeated request must not re-invoke the native dialog method.
      expect(await requester.request(), batteryAlreadyRequested);

      expect(calls, hasLength(1));
      expect(requester.hasRequested, isTrue);
    });

    test("a concurrent second call cannot stack the OS dialog", () async {
      final gate = Completer<String>();
      final container = buildContainer(
        caller: () async {
          calls.add("call");
          return gate.future;
        },
      );
      addTearDown(container.dispose);

      final requester = container.read(batteryOptimizationRequesterProvider);
      final first = requester.request();
      final second = requester.request();

      // The second call is rejected while the first is still in flight.
      expect(await second, batteryAlreadyRequested);
      gate.complete(batteryRequested);
      expect(await first, batteryRequested);
      expect(calls, hasLength(1));
    });

    test("the explanation is fixed Russian copy free of account data", () {
      expect(batteryOptimizationExplanation, contains("оптимизацию батареи"));
      expect(batteryOptimizationExplanation, contains("VPN"));

      // No email, URL, token, config fragment or credential may be rendered.
      for (final fragment in const <String>[
        "@",
        "http://",
        "https://",
        "bearer ",
        "vless://",
        "fd=",
        "пароль",
        "token",
      ]) {
        expect(
          batteryOptimizationExplanation.toLowerCase().contains(fragment),
          isFalse,
          reason: "leaked '$fragment' in the battery explanation",
        );
      }
    });

    test("only stable codes are returned — no raw value is rendered or logged",
        () async {
      const allowed = <String>{
        batteryGranted,
        batteryRequested,
        batteryAlreadyRequested,
        batteryUnavailable,
      };
      final container = buildContainer(
        caller: () async {
          // A fake raw platform message must never cross the seam.
          return "raw:token=abc;link=https://x;config=vless://y";
        },
      );
      addTearDown(container.dispose);

      final requester = container.read(batteryOptimizationRequesterProvider);
      final result = await requester.request();
      expect(allowed.contains(result), isTrue);
      expect(result, batteryUnavailable);

      // The explanation and the stable code vocabulary are the only strings
      // this module exposes; none may carry a link, token or config fragment.
      final exposed = <String>[
        batteryOptimizationExplanation,
        batteryGranted,
        batteryRequested,
        batteryAlreadyRequested,
        batteryUnavailable,
      ].join(" ").toLowerCase();
      for (final fragment in const <String>[
        "https://",
        "http://",
        "vless://",
        "bearer ",
        "token=",
        "fd=",
      ]) {
        expect(exposed.contains(fragment), isFalse);
      }
    });
  });
}
