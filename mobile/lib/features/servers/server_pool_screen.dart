import "dart:async";

import "package:connectivity_plus/connectivity_plus.dart";
import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_riverpod/legacy.dart" show StateProvider;
import "package:go_router/go_router.dart";

import "../../app/theme.dart";
import "../../core/connectivity/connectivity_service.dart";
import "../../core/db/app_database.dart";
import "../../core/vpn/connected_stats.dart" show ConnectedStats, connectedStatsProvider;
import "../../core/vpn/connection_notifier.dart" show connectionNotifierProvider;
import "../../core/vpn/connection_state.dart" show ConnPhase;
import "../../core/vpn/error_mapping.dart" show errorCodeFrom, errorToastFor;
import "../auth/providers.dart" show currentUserProvider;
import "../auth/widgets/error_toast.dart";
import "../home/providers.dart" show currentTabProvider;
import "../profile/profile_sheet.dart" show ProfileSheet;
import "providers.dart";
import "server.dart";

import "widgets/auto_select_card.dart";
import "widgets/connect_button.dart";
import "widgets/connect_panel.dart";
import "widgets/main_header.dart";
import "widgets/no_key_banner.dart";
import "widgets/pool_toolbar.dart";
import "widgets/server_card.dart";

/// Guards the refresh/connect buttons while a probe is in flight.
final poolBusyProvider = StateProvider<bool>((ref) => false);

/// One-shot guard for silent background ping on first server load.
final _autoPingDoneProvider = StateProvider<bool>((ref) => false);

/// Read-only network chip label from the real `connectivity_plus` stream.
///
/// There is no manual network toggle and no simulated status (D-11/D-19).
final networkLabelProvider = StreamProvider<String>((ref) {
  final service = ref.watch(connectivityServiceProvider);
  return service.connectivityStream.map(_networkLabel);
});

String _networkLabel(List<ConnectivityResult> results) {
  if (results.isEmpty || results.contains(ConnectivityResult.none)) {
    return "Нет сети";
  }
  if (results.contains(ConnectivityResult.wifi)) {
    return "Wi-Fi";
  }
  if (results.contains(ConnectivityResult.mobile)) {
    return "LTE";
  }
  if (results.contains(ConnectivityResult.ethernet)) {
    return "Ethernet";
  }
  return "Онлайн";
}

/// Most recent successful server of each tab, driving the «последний» chip.
final lastGoodProvider = FutureProvider.family<List<LastGoodData>, PoolTab>(
  (ref, tab) async => ref.read(pingDaoProvider).lastGoodFor(tab.wireName),
);

/// Full prototype main screen (D-15/D-17/D-18/D-19/D-20/D-21).
///
/// No bottom `NavigationBar` (the router swap is 19-08), no `load` bar, no
/// simulated ping/connection/IP/traffic and no secrets. The «Подключить»
/// button only selects a server; the VPN core is phase 20.
class ServerPoolScreen extends ConsumerWidget {
  /// Creates the pool screen.
  const ServerPoolScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(currentTabProvider);
    final poolsAsync = ref.watch(serverPoolProvider);
    final busy = ref.watch(poolBusyProvider);
    final network = ref.watch(networkLabelProvider).value ?? "Онлайн";
    final lastGood = <LastGoodData>[
      ...ref.watch(lastGoodProvider(PoolTab.simple)).value ?? <LastGoodData>[],
      ...ref.watch(lastGoodProvider(PoolTab.whitelist)).value ?? <LastGoodData>[],
    ];
    final selectedId = ref.watch(selectionProvider(tab));
    final outcome = ref.watch(connectControllerProvider);
    final connection = ref.watch(connectionNotifierProvider);
    // Avoid 1 Hz whole-screen rebuilds when not connected.
    final stats = connection.phase == ConnPhase.connected
        ? ref.watch(connectedStatsProvider)
        : ConnectedStats.empty;
    final pools = poolsAsync.value;
    final hasKey = pools?.hasActiveKey ?? false;
    final best = ref.watch(bestServerProvider(tab));

    // FSM errors surface through the stable code → locked RU toast mapping;
    // no raw provider text and no phase-20 stub copy reaches the panel.
    final fsmNotice = connection.phase == ConnPhase.error &&
            connection.errorCode != null
        ? errorToastFor(errorCodeFrom(connection.errorCode!)).message
        : null;

    ref.listen<ConnectOutcome?>(connectControllerProvider, (previous, next) {
      if (next == null || identical(previous, next)) {
        return;
      }
      _announceOutcome(context, next);
    });

    // Silent first-load ping: populate RTTs in background without busy/toast.
    ref.listen<AsyncValue<ServerPools>>(serverPoolProvider, (prev, next) {
      final data = next.asData?.value;
      if (data == null || !data.hasActiveKey) return;
      if (ref.read(_autoPingDoneProvider)) return;
      final all = <Server>[...data.simple, ...data.whitelist];
      if (all.isEmpty) return;
      final rows = _allFreshRows(ref, all);
      if (rows.isNotEmpty) {
        ref.read(_autoPingDoneProvider.notifier).state = true;
        return;
      }
      ref.read(_autoPingDoneProvider.notifier).state = true;
      unawaited(ref.read(connectControllerProvider.notifier).silentRefreshIfStale());
    });


    // While a tunnel is up its real server wins over the phase-19 selection:
    // a manual pick or an expired best sample must never hide which server
    // the phone is actually tunnelling through.
    final connectedId = connection.phase == ConnPhase.connected
        ? connection.serverId
        : null;
    final effectiveId = connectedId ??
        (outcome?.ok == true && outcome?.serverId != null
            ? outcome?.serverId
            : selectedId);
    final allServers = <Server>[...?pools?.simple, ...?pools?.whitelist];
    Server? selected;
    for (final server in allServers) {
      if (server.id == effectiveId) {
        selected = server;
        break;
      }
    }
    var selectedSample = selected == null
        ? null
        : _sampleFor(ref, selected.id, allServers);
    // A pre-connect sample is not the live tunnel RTT: while connected the
    // panel shows an honest «—» instead of an old number.
    if (connectedId != null) {
      selectedSample = null;
    }

    final user = ref.watch(currentUserProvider);
    final localPart = user?.email?.split("@").first;
    final greetingName = (localPart == null || localPart.isEmpty)
        ? "друг"
        : localPart[0].toUpperCase() + localPart.substring(1);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    MainHeader(
                      keyMeta: pools?.key,
                      connected: connection.phase == ConnPhase.connected,
                      refreshing: busy,
                      onRefresh: () => unawaited(_refresh(context, ref, tab)),
                      onShop: () => context.go('/shop'),
                      onLogic: () => _logicSheet(context),
                      onProfile: () => _profileSheet(context),
                      greetingName: greetingName,
                    ),
                    if (pools != null &&
                        pools.error != null &&
                        pools.error != "no_active_key")
                      NoKeyBanner(
                        message: pools.notice ?? "Нет соединения. Повторите",
                        actionLabel: "Повторить",
                        onAction: () => ref.invalidate(serverPoolProvider),
                        isError: true,
                      )
                    else if (pools != null && !hasKey)
                      NoKeyBanner(
                        message: pools.key == null
                            ? "Нет ключа"
                            : "Ключ неактивен — серверы недоступны",
                        actionLabel: "Купить",
                        onAction: () => context.go('/shop'),
                      ),
                    PoolToolbar(
                      networkLabel: network,
                      refreshing: busy,
                      onRefresh: () => unawaited(_refresh(context, ref, tab)),
                    ),
                    ConnectButton(
                      phase: connection.phase,
                      hasKey: hasKey,
                      onPressed: (!hasKey)
                          ? () => context.go('/shop')
                          : (connection.phase == ConnPhase.disconnecting
                              ? null
                              : () => unawaited(_connect(context, ref, tab))),
                    ),
                    poolsAsync.when(
                      skipLoadingOnReload: true,
                      skipLoadingOnRefresh: true,
                      data: (data) => _list(
                        context,
                        ref,
                        tab,
                        data,
                        lastGood,
                        effectiveId,
                        best,
                        connectedId == null ? null : selected,
                      ),
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            CircularProgressIndicator(),
                            SizedBox(height: 14),
                            Text(
                              "Загружаем серверы…",
                              style: TextStyle(color: AppTheme.muted),
                            ),
                          ],
                        ),
                      ),
                      error: (_, _) {
                        final previous = poolsAsync.asData?.value;
                        if (previous != null) {
                          return _list(
                            context,
                            ref,
                            tab,
                            previous,
                            lastGood,
                            effectiveId,
                            best,
                            connectedId == null ? null : selected,
                          );
                        }
                        return _retry(context, ref);
                      },
                    ),
                  ],
                ),
              ),
            ),
            ConnectPanel(
              selected: selected,
              sample: selectedSample,
              hasKey: hasKey,
              phase: connection.phase,
              stats: stats,
              outcomeNotice: fsmNotice,
              onConnect: () => unawaited(_connect(context, ref, tab)),
              onBuy: () => context.go('/shop'),
            ),
          ],
        ),
      ),
    );
  }

  PingCacheData? _sampleFor(
    WidgetRef ref,
    String id,
    List<Server> servers,
  ) {
    final rows = _allFreshRows(ref, servers);
    for (final row in rows) {
      if (row.serverId == id) {
        return row;
      }
    }
    return null;
  }

  List<PingCacheData> _allFreshRows(WidgetRef ref, List<Server> servers) {
    // Merge per-tab caches so a merged server list still finds each sample.
    final tabs = <PoolTab>{for (final s in servers) s.tab};
    final rows = <PingCacheData>[];
    for (final t in tabs.isEmpty ? PoolTab.values : tabs) {
      rows.addAll(
        freshPingRows(ref.watch(pingCacheProvider(t)).value ?? <PingCacheData>[]),
      );
    }
    return rows;
  }

  Widget _list(
    BuildContext context,
    WidgetRef ref,
    PoolTab tab,
    ServerPools pools,
    List<LastGoodData> lastGood,
    String? selectedId,
    Server? best,
    Server? connected,
  ) {
    final servers = pools.hasActiveKey
        ? <Server>[...pools.simple, ...pools.whitelist]
        : <Server>[];
    final rows = _allFreshRows(ref, servers);
    final byId = <String, PingCacheData>{
      for (final row in rows) row.serverId: row,
    };
    // Sort by ping ascending: online with RTT first, then unknown, then offline.
    servers.sort((a, b) {
      final sa = byId[a.id];
      final sb = byId[b.id];
      int rank(PingCacheData? s) {
        if (s == null) return 2; // unknown/no sample
        if (s.online && s.rtt != null) return 0;
        if (s.online) return 1;
        return 3; // offline
      }
      final ra = rank(sa);
      final rb = rank(sb);
      if (ra != rb) return ra.compareTo(rb);
      if (ra == 0) return sa!.rtt!.compareTo(sb!.rtt!);
      return a.name.compareTo(b.name);
    });
    final lastGoodId = lastGood.isEmpty ? null : lastGood.first.serverId;
    final allOffline =
        servers.isNotEmpty &&
        rows.isNotEmpty &&
        rows.where((row) => row.online).isEmpty;

    if (servers.isEmpty || allOffline) {
      return _emptyState(context, ref, tab);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AutoSelectCard(
            best: best,
            sample: best == null ? null : byId[best.id],
            connected: connected,
            selected: selectedId == null || selectedId == "auto",
            onTap: () => unawaited(_select(ref, tab, "auto")),
          ),
          for (final server in servers)
            ServerCard(
              server: server,
              sample: byId[server.id],
              selected: selectedId == server.id,
              lastGood: lastGoodId == server.id,
              onTap: () => unawaited(_select(ref, tab, server.id)),
            ),
        ],
      ),
    );
  }

  Widget _emptyState(BuildContext context, WidgetRef ref, PoolTab tab) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.cloud_off_outlined, size: 48, color: AppTheme.dim),
            const SizedBox(height: 12),
            Text(
              "Серверы пока не загрузились",
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppTheme.muted,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              "Потяните обновление или попробуйте ещё раз",
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.dim,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => ref.invalidate(serverPoolProvider),
              child: const Text("Повторить"),
            ),
          ],
        ),
      ),
    );
  }

  Widget _retry(BuildContext context, WidgetRef ref) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Icon(Icons.error_outline, size: 48, color: AppTheme.red),
        const SizedBox(height: 12),
        const Text("Нет соединения. Повторите"),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => ref.invalidate(serverPoolProvider),
          child: const Text("Повторить"),
        ),
      ],
    ),
  );

  Future<void> _select(WidgetRef ref, PoolTab tab, String id) async {
    await ref.read(selectionProvider(tab).notifier).select(id);
  }

  Future<void> _refresh(
    BuildContext context,
    WidgetRef ref,
    PoolTab tab,
  ) async {
    ref.read(poolBusyProvider.notifier).state = true;
    try {
      final result = await ref
          .read(connectControllerProvider.notifier)
          .refresh(tab);
      if (!context.mounted) {
        return;
      }
      if (result.ok) {
        showSuccessToast(context, result.notice ?? "Пинг обновлён");
      } else {
        showErrorToast(context, result.notice ?? "Повторить");
      }
    } finally {
      ref.read(poolBusyProvider.notifier).state = false;
    }
  }

  Future<void> _connect(
    BuildContext context,
    WidgetRef ref,
    PoolTab tab,
  ) async {
    final notifier = ref.read(connectionNotifierProvider.notifier);
    final phase = ref.read(connectionNotifierProvider).phase;
    if (phase == ConnPhase.connecting || phase == ConnPhase.pinging) {
      // «Подключение…» tap cancels the in-flight attempt through the FSM.
      await notifier.cancel();
      return;
    }
    if (phase == ConnPhase.connected) {
      await notifier.disconnect();
      return;
    }
    final savedId = ref.read(selectionProvider(tab));
    final auto = savedId == null || savedId == "auto";
    await notifier.connect(
      tab,
      auto: auto,
      manualServerId: auto ? null : savedId,
    );
  }

  void _announceOutcome(BuildContext context, ConnectOutcome outcome) {
    if (!context.mounted || outcome.ok) {
      // A successful selection is owned by the FSM; it announces its own
      // transitions and toasts. A refresh shows «Пинг обновлён» in _refresh.
      return;
    }
    showErrorToast(context, outcome.notice ?? "Нет доступных серверов");
  }

  void _logicSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => const _LogicSheet(),
    );
  }

  void _profileSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => const ProfileSheet(),
    );
  }
}

/// «Как это работает» sheet stub using the prototype's six steps.
class _LogicSheet extends StatelessWidget {
  const _LogicSheet();

  static const String _step1 =
      "Два пула серверов — обычные серверы и "
      "VLESS+Reality с SNI разрешённых доменов.";
  static const String _step2 =
      "Автопинг через ядро — не ICMP, а urltest: "
      "HTTP-запрос через каждый outbound.";
  static const String _step3 =
      "Быстрый путь — до 3 успешных серверов, "
      "таймаут 800 мс.";
  static const String _step4 =
      "Полный пинг и ранкинг — параллельная проверка "
      "всех серверов за 2 с, кеш 60 секунд.";
  static const String _step5 =
      "Смена сети — Wi-Fi ↔ LTE инвалидирует кеш "
      "и запускает ре-пинг.";
  static const String _step6 =
      "Ключ = подписка — конфиги приходят только "
      "при активном ключе.";
  static const List<String> _steps = <String>[
    _step1,
    _step2,
    _step3,
    _step4,
    _step5,
    _step6,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text("Как это работает", style: theme.textTheme.headlineSmall),
          const SizedBox(height: 16),
          for (var index = 0; index < _steps.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    "${index + 1}. ",
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: AppTheme.lime,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _steps[index],
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
