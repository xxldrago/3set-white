import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

import "package:mobile/app/theme.dart";
import "package:mobile/core/db/app_database.dart";
import "package:mobile/core/vpn/connected_stats.dart";
import "package:mobile/core/vpn/connection_state.dart";
import "package:mobile/features/servers/server.dart";
import "package:mobile/features/servers/widgets/connect_panel.dart";

Server _server() => Server.fromJson(<String, dynamic>{
      "id": "srv-1",
      "name": "Москва-1",
      "city": "Москва",
      "cc": "RU",
      "flag": "🇷🇺",
      "proto": "VLESS",
      "tab": "simple",
      "host": "127.0.0.1",
      "port": 443,
      "protocol": "vless",
      "outbound": <String, dynamic>{"type": "vless", "tag": "srv-srv-1"},
    });

PingCacheData _sample() => PingCacheData(
      serverId: "srv-1",
      tab: "simple",
      rtt: 42,
      online: true,
      ts: DateTime.now().millisecondsSinceEpoch,
      approx: false,
    );

Widget _panel({
  required ConnPhase phase,
  required ConnectedStats stats,
  String? notice,
  Server? selected,
  PingCacheData? sample,
  bool hasKey = true,
}) =>
    MaterialApp(
      theme: AppTheme.dark,
      home: Scaffold(
        body: ConnectPanel(
          selected: selected,
          sample: sample,
          hasKey: hasKey,
          phase: phase,
          stats: stats,
          outcomeNotice: notice,
          onConnect: () {},
          onBuy: () {},
        ),
      ),
    );

void main() {
  testWidgets("idle panel shows honest dashes and server info", (
    tester,
  ) async {
    await tester.pumpWidget(
      _panel(
        phase: ConnPhase.idle,
        stats: ConnectedStats.empty,
        selected: _server(),
        sample: _sample(),
      ),
    );

    expect(find.text("—"), findsOneWidget);
    expect(find.text("—:—:—"), findsOneWidget);
    expect(find.text("↓ 0.00   ↑ 0.00"), findsOneWidget);
    expect(find.text("VLESS"), findsOneWidget);
    expect(find.text("42 мс"), findsOneWidget);
    expect(find.text("🇷🇺"), findsOneWidget);
    expect(find.text("Москва"), findsOneWidget);
  });

  testWidgets("connected panel renders live IP, timer and traffic cells", (
    tester,
  ) async {
    final stats = ConnectedStats(
      ip: "203.0.113.7",
      down: 1572864,
      up: 262144,
      available: true,
      elapsedSeconds: 65,
      rtt: 37,
    );
    await tester.pumpWidget(
      _panel(
        phase: ConnPhase.connected,
        stats: stats,
        selected: _server(),
      ),
    );

    expect(find.text("203.0.113.7"), findsOneWidget);
    expect(find.text("00:01:05"), findsOneWidget);
    expect(find.text("↓ 1.50   ↑ 0.25"), findsOneWidget);
    expect(find.text("через туннель"), findsOneWidget);
    expect(find.text("37 мс"), findsOneWidget);
  });

  testWidgets("error phase shows notice", (tester) async {
    await tester.pumpWidget(
      _panel(
        phase: ConnPhase.error,
        stats: ConnectedStats.empty,
        notice: "Нужно разрешение VPN",
      ),
    );

    expect(find.text("Нужно разрешение VPN"), findsOneWidget);
  });
}
