import "dart:async";
import "dart:convert";

import "package:connectivity_plus/connectivity_plus.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../app/constants.dart" show ConnectivityConfig;
import "../../core/connectivity/connectivity_service.dart"
    show connectivityServiceProvider;
import "../../features/home/providers.dart" show currentTabProvider;
import "../../features/servers/providers.dart"
    show
        ConnectOutcome,
        connectControllerProvider,
        pingCacheProvider,
        pingDaoProvider,
        selectionProvider;
import "../../features/servers/server.dart" show PoolTab;
import "../../utils/logger.dart";
import "captive_portal_probe.dart" show CaptiveProbeResult, captiveProbeProvider;
import "../crash/crash_reporter.dart"
    show connectSuccessEvent, crashReporterProvider;
import "config_repository.dart";
import "connection_state.dart";
import "entitlement_monitor.dart"
    show
        EntitlementStatus,
        entitlementProbeProvider,
        entitlementRecheckIntervalProvider,
        entitlementTimerProvider;
import "error_mapping.dart";
import "legacy_config.dart";
import "restart_backoff.dart";
import "vpn_bridge.dart";

/// Sink for connection transition events. Each event is EXACTLY
/// `{from, to, reason}` — no config, link, token, fd or raw error text (D-13).
typedef ConnectionTransitionLog = void Function(Map<String, Object?> event);

/// Default structured sink: `createLogger('ConnectionNotifier')` + pino-style
/// fields. Tests override this provider with an in-memory recorder.
final Provider<ConnectionTransitionLog> connectionTransitionLogProvider =
    Provider<ConnectionTransitionLog>((ref) {
  final logger = createLogger("ConnectionNotifier");
  return (event) =>
      logger.logStructured(LogLevel.info, "transition", event);
});

/// The single owner of connection state (D-13).
///
/// Every phase change goes through `_transition`, which logs `{from,to,reason}`
/// and is guarded by the generation token so a stale completion can never
/// overwrite a newer state. Cancel/revoke await native stop before idle (D-14)
/// so no orphan tunnel survives; only stable codes reach toasts and logs.
final NotifierProvider<ConnectionNotifier, ConnectionState>
    connectionNotifierProvider =
    NotifierProvider<ConnectionNotifier, ConnectionState>(
  ConnectionNotifier.new,
);

/// App-level listener wiring real OS connectivity changes into the FSM (D-15).
///
/// `App.build` watches this so the subscription lives as long as the app, the
/// same pattern used by `networkPingInvalidationProvider`. Keeping the stream
/// subscription here (rather than in [ConnectionNotifier.build]) lets pure
/// unit tests exercise the FSM without a Flutter platform binding.
final Provider<bool> connectionReconnectListenerProvider =
    Provider<bool>((ref) {
  final service = ref.read(connectivityServiceProvider);
  final subscription = service.connectivityStream.distinct().listen(
        (results) => ref
            .read(connectionNotifierProvider.notifier)
            .onConnectivityChanged(results),
      );
  ref.onDispose(subscription.cancel);
  return true;
});

/// Injectable D-15 debounce timer factory; overridden in unit tests so a
/// cancelled reconnect timer can be asserted without waiting 500 ms.
typedef ReconnectDebounceTimer = Timer Function(
  Duration duration,
  void Function() callback,
);

/// Seam for the network-change debounce timer (no timer waiting in tests).
final Provider<ReconnectDebounceTimer> reconnectDebounceTimerProvider =
    Provider<ReconnectDebounceTimer>(
  (ref) => (duration, callback) => Timer(duration, callback),
);

/// Guarded connection FSM: pinging → connecting → connected, with `error`.
class ConnectionNotifier extends Notifier<ConnectionState> {
  /// Incremented on every new attempt/cancel; stale completions are ignored.
  int _generation = 0;

  /// Last attempted selection, preserved so the snack bar's «Повторить»
  /// action retries the SAME failed attempt instead of just hiding (IN-01).
  PoolTab? _lastTab;
  String? _lastServerId;

  /// Native `revoked`/`disconnect` events are fed into the same guarded FSM.
  StreamSubscription<VpnBridgeEvent>? _eventsSubscription;

  /// Coalesces genuine network changes with the locked 500 ms debounce (D-15).
  Timer? _reconnectDebounce;

  /// Previous result set, used to ignore `ConnectivityResult.vpn` self-changes.
  List<ConnectivityResult>? _lastConnectivity;

  /// Start instant of the current native start, used only to attach a real
  /// duration to the `connect_success` event. Never read by the FSM or UI.
  DateTime? _tunnelAttemptStartedAt;

  /// Periodic server-entitlement re-check while a tunnel is up (revocation).
  Timer? _entitlementTimer;

  /// One-shot re-check at the server-reported expiry instant.
  Timer? _expiryTimer;

  @override
  ConnectionState build() {
    _generation = 0;
    _eventsSubscription?.cancel();
    _eventsSubscription =
        ref.read(vpnBridgeProvider).events.listen(_onBridgeEvent);
    ref.onDispose(() {
      _eventsSubscription?.cancel();
      _reconnectDebounce?.cancel();
      _stopEntitlementWatch();
    });
    return const ConnectionState();
  }

  /// Cancels an in-flight attempt (`pinging` or `connecting`) without ever
  /// leaving an orphan tunnel.
  ///
  /// D-13/D-14: both phases show «Подключение…» and are therefore cancellable;
  /// `→ disconnecting`, then `await bridge.stop()` completes BEFORE `idle`.
  /// The generation bump makes a late selection/connect stale.
  Future<void> cancel() async {
    if (state.phase != ConnPhase.connecting &&
        state.phase != ConnPhase.pinging) return;
    ref.read(restartBackoffProvider).cancel();
    final generation = ++_generation;
    _transition(ConnPhase.disconnecting, reason: "cancel_requested");
    if (!await _awaitStop(generation)) return;
    if (generation != _generation) return;
    _transition(ConnPhase.idle, reason: "cancelled");
    ref.read(connectionToastProvider)(errorToastFor(ErrorCode.cancelled));
  }

  /// Disconnects an active tunnel, awaiting stop before idle. Kill switch is
  /// always on, so the user is told traffic outside the VPN is blocked (D-12).
  Future<void> disconnect({bool notifyKillSwitch = true}) async {
    if (state.phase != ConnPhase.connected) return;
    ref.read(restartBackoffProvider).cancel();
    final generation = ++_generation;
    _transition(ConnPhase.disconnecting, reason: "disconnect_requested");
    if (!await _awaitStop(generation)) return;
    if (generation != _generation) return;
    _transition(ConnPhase.idle, reason: "disconnected");
    // A captive-portal disconnect emits its own locked toast instead; showing
    // the kill-switch notice too would produce two toasts for one event.
    if (notifyKillSwitch) {
      ref
          .read(connectionToastProvider)
          (errorToastFor(ErrorCode.killSwitchNotice));
    }
  }

  /// Awaits the native stop; on failure stays in `error` (never a fake idle).
  Future<bool> _awaitStop(int generation) async {
    try {
      await ref.read(vpnBridgeProvider).stop();
      return true;
    } on VpnBridgeException catch (error) {
      if (generation == _generation) {
        _fail(error.code, reason: "stop_failed");
      }
      return false;
    }
  }

  void _onBridgeEvent(VpnBridgeEvent event) {
    switch (event.code) {
      case "revoked":
        _handleRevoked();
      case "disconnect":
        disconnect();
      case "core_stopped":
        // A native death/status-probe callback, never a simulated crash.
        handleCoreStopped();
    }
  }

  /// OS consent removed mid-tunnel: `error → disconnecting → idle` with the
  /// permission toast, and a real native stop before idle (D-11).
  Future<void> _handleRevoked() async {
    // IN-02: consent is gone; a queued 1/2/4 s retry must not fire a pointless
    // reconnect (and a second permission prompt) after revocation.
    ref.read(restartBackoffProvider).cancel();
    final generation = ++_generation;
    _transition(
      ConnPhase.error,
      reason: "permission_revoked",
      errorCode: "revoked",
    );
    _emitError("revoked");
    _transition(ConnPhase.disconnecting, reason: "revoke_cleanup");
    if (!await _awaitStop(generation)) return;
    if (generation != _generation) return;
    _transition(ConnPhase.idle, reason: "revoked_cleanup_done");
  }

  /// Connect using the phase-19 selection step, then backend config, then the
  /// native bridge. `connected` is set only after [VpnBridge.start] returns.
  Future<void> connect(
    PoolTab tab, {
    required bool auto,
    String? manualServerId,
  }) async {
    final generation = ++_generation;
    _lastTab = tab;
    _lastServerId = manualServerId;
    _transition(ConnPhase.pinging, reason: "connect_requested");

    final ConnectOutcome outcome;
    try {
      outcome = await ref.read(connectControllerProvider.notifier).connect(
            tab,
            auto: auto,
            manualServerId: manualServerId,
          );
    } on Object {
      if (generation == _generation) {
        _fail("unreachable", reason: "selection_error");
      }
      return;
    }
    if (generation != _generation) return;

    // D-13: blocked → auth error; all_offline/no_servers → unreachable.
    if (!outcome.ok) {
      _fail(
        outcome.blocked ? "no_active_key" : "unreachable",
        reason: "selection_failed",
      );
      return;
    }
    final serverId = outcome.serverId;
    if (serverId == null || serverId.isEmpty) {
      _fail("config_invalid", reason: "missing_server_id");
      return;
    }

    await _startTunnel(serverId, generation, reason: "server_selected");
  }

  /// Runs the one shared `connecting` path: refetch `/config`, OS consent and
  /// the native start. Guarded by the same [generation] used by [connect] and
  /// [reconnect], so a stale completion can never announce a second tunnel.
  ///
  /// During a core restart, [onFailure] feeds the bounded backoff instead of
  /// going terminal immediately (auth/permission failures stay terminal).
  Future<void> _startTunnel(
    String serverId,
    int generation, {
    required String reason,
    String completionReason = "tunnel_up",
    void Function()? onFailure,
  }) async {
    _transition(
      ConnPhase.connecting,
      reason: reason,
      serverId: serverId,
    );
    // A reselect on reconnect may have changed the server; keep the latest.
    _lastServerId = serverId;

    Map<String, dynamic> config;
    try {
      config = await ref.read(configRepositoryProvider).fetch(serverId);
    } on ConfigRepositoryException catch (error) {
      // 23.1 / WR-02: the bounded interval crosses with the stable code; the
      // raw provider message never does. The FSM maps it to frozen RU copy.
      _handleStartFailure(
        error.code,
        "config_failed",
        generation,
        onFailure,
        retryAfterSec: error.retryAfterSec,
      );
      return;
    } on Object {
      // WR-01: never leave `connecting` on an unexpected config failure.
      _handleStartFailure(
        "config_invalid",
        "config_failed",
        generation,
        onFailure,
      );
      return;
    }
    if (generation != _generation) return;
    // The deployed backend may still emit the pre-1.14 Reality/`encryption`
    // shape; rewrite it with the same normaliser the ping path uses, before
    // the opaque config reaches the native bridge.
    config = normalizeLegacyConfig(config);

    final bridge = ref.read(vpnBridgeProvider);
    try {
      // OS VPN consent (D-10). A denial stays an error with a stable code.
      await bridge.prepare();
    } on VpnBridgeException catch (error) {
      _handleStartFailure(
        error.code,
        // macOS has no tunnel implementation; do not claim denied consent.
        error.code == "vpn_unsupported"
            ? "tunnel_unsupported"
            : "permission_denied",
        generation,
        onFailure,
      );
      return;
    } on Object {
      // WR-01: an unexpected prepare failure must still reach `error` + toast.
      _handleStartFailure(
        "config_invalid",
        "permission_denied",
        generation,
        onFailure,
      );
      return;
    }
    if (generation != _generation) return;
    // A real duration for the crash event, set only on the current generation
    // after the last guard. Never a simulated or timer-derived value.
    _tunnelAttemptStartedAt = DateTime.now();

    try {
      // The config is opaque: serialized straight to the bridge, never logged
      // or rendered. No sleep, no fake connected, no simulated IP (D-20).
      await bridge.start(jsonEncode(config));
    } on VpnBridgeException catch (error) {
      await _abortStart(
        _safeBridgeCode(error.code),
        generation,
        onFailure,
      );
      return;
    } on Object {
      // WR-01 safety net: a bridge that throws something other than
      // VpnBridgeException still fails the FSM closed with a stable code.
      await _abortStart(
        "config_invalid",
        generation,
        onFailure,
      );
      return;
    }
    if (generation != _generation) return;

    _transition(
      ConnPhase.connected,
      reason: completionReason,
      serverId: serverId,
      connectedAt: DateTime.now(),
    );
    // A healthy session clears the restart failure count (D-18).
    ref.read(restartBackoffProvider).reset();

    // Every tunnel-up starts the entitlement watchdog. /config gates the key
    // only at connect time, so a key that expires past grace or is revoked is
    // noticed here and the tunnel is stopped instead of tunnelling for free.
    _startEntitlementWatch();

    // 23.9/T-23-13: the ONLY connect_success site — emitted after the
    // generation guard and the real connected transition. No timer, retry
    // tick, demo flag or failed branch emits this event.
    final attemptStartedAt = _tunnelAttemptStartedAt;
    _tunnelAttemptStartedAt = null;
    final durationMs = attemptStartedAt == null
        ? 0
        : DateTime.now().difference(attemptStartedAt).inMilliseconds;
    unawaited(_emitCrashEvent(
      connectSuccessEvent,
      fields: <String, Object?>{
        "reason": completionReason,
        "durationMs": durationMs,
      },
    ));

    // D-02/D-03: run the real probe ONLY from this guarded tunnel-up generation.
    // Never awaited — the portal branch owns its own disconnect/toast/retry and
    // must not block the FSM that just reached `connected`.
    unawaited(_probeCaptivePortal(generation));
  }

  /// Releases the OS tunnel that a failed native start already registered.
  ///
  /// The native `start` call establishes the interface before the core can
  /// reject the config, so the stop runs BEFORE the FSM leaves `connecting`
  /// (D-14: a failed start never leaves an orphan tunnel). The observed
  /// failure itself is not retried here: the generation guard still owns a
  /// cancel, and the original code/reason decide the error + toast, so a stop
  /// failure can never rewrite the surfaced `config_invalid`.
  Future<void> _abortStart(
    String code,
    int generation,
    void Function()? onFailure,
  ) async {
    if (generation != _generation) return;
    _transition(ConnPhase.disconnecting, reason: "start_failure_cleanup");
    try {
      await ref.read(vpnBridgeProvider).stop();
    } on Object {
      // Best effort: the failed start owns the surfaced code and toast.
    }
    if (generation != _generation) return;
    _handleStartFailure(
      code,
      "bridge_start_failed",
      generation,
      onFailure,
    );
  }

  /// Starts the live-tunnel entitlement watchdog.
  ///
  /// One immediate SERVER observation learns the real deadline (an unknown
  /// result changes nothing), then a fixed interval re-checks for a revoked or
  /// disabled key. Nothing here is a local entitlement decision: the server's
  /// connectable-key predicate already owns the grace window (D-10).
  void _startEntitlementWatch() {
    _stopEntitlementWatch();
    _entitlementTimer = ref.read(entitlementTimerProvider)(
      ref.read(entitlementRecheckIntervalProvider),
      () => unawaited(_recheckEntitlement("entitlement_periodic")),
    );
    unawaited(_recheckEntitlement("entitlement_initial"));
  }

  /// Cancels both entitlement timers; safe to call from any phase.
  void _stopEntitlementWatch() {
    _entitlementTimer?.cancel();
    _entitlementTimer = null;
    _expiryTimer?.cancel();
    _expiryTimer = null;
  }

  /// One guarded entitlement observation while connected.
  ///
  /// A definite loss stops the tunnel; an unknown result fails OPEN (a flaky
  /// network must never drop a working tunnel) and never emits a toast.
  Future<void> _recheckEntitlement(String reason) async {
    if (state.phase != ConnPhase.connected) return;
    final generation = _generation;
    final EntitlementStatus status;
    try {
      status = await ref.read(entitlementProbeProvider)();
    } on Object {
      // Fail open: an unexpected probe failure must never drop a live tunnel.
      return;
    }
    if (generation != _generation || state.phase != ConnPhase.connected) {
      return;
    }
    if (status.hasKey == false) {
      await _disconnectLostEntitlement(reason);
      return;
    }
    _scheduleExpiryRecheck(status.expiresAt);
  }

  /// Arms one check exactly at the server-reported expiry instant. When the
  /// server still honours the key then (grace), the answer is `hasKey == true`
  /// and the tunnel stays up.
  void _scheduleExpiryRecheck(DateTime? expiresAt) {
    if (expiresAt == null) return;
    final delay = expiresAt.difference(DateTime.now());
    // Past instants are covered by the periodic check; absurd far-future values
    // (bad wire data) are ignored rather than armed for years.
    if (delay.isNegative || delay > const Duration(days: 3650)) return;
    _expiryTimer?.cancel();
    _expiryTimer = ref.read(entitlementTimerProvider)(
      delay,
      () => unawaited(_recheckEntitlement("key_expired")),
    );
  }

  /// Stops a tunnel whose entitlement is gone: real native stop before idle,
  /// then the fixed «Нет активного ключа» toast. No auto-reconnect, because a
  /// reconnect would only be rejected by /config.
  Future<void> _disconnectLostEntitlement(String reason) async {
    final generation = ++_generation;
    _stopEntitlementWatch();
    _transition(ConnPhase.disconnecting, reason: reason);
    if (!await _awaitStop(generation)) return;
    if (generation != _generation) return;
    _transition(ConnPhase.idle, reason: "${reason}_cleanup");
    ref.read(connectionToastProvider)(errorToastFor(ErrorCode.noActiveKey));
  }

  /// Real generate_204 probe through the live tunnel (D-02/D-03).
  ///
  /// The generation and connected-phase guards repeat the tunnel-up checks so
  /// a late/stale result can never touch a newer session. On a portal result
  /// the D-15 debounce is cancelled first, the existing `disconnect()` path is
  /// awaited to a real idle, and exactly one fixed toast with a real retry
  /// callback is emitted. No auto-reconnect and no second disconnect path.
  Future<void> _probeCaptivePortal(int generation) async {
    try {
      final result = await ref.read(captiveProbeProvider)();
      if (generation != _generation || state.phase != ConnPhase.connected) {
        return;
      }
      if (result != CaptiveProbeResult.portal) return;

      // T-23-06: a queued 500 ms network-change reconnect must not race this
      // disconnect; cancel it before touching the tunnel.
      _reconnectDebounce?.cancel();
      _reconnectDebounce = null;

      // Reuse the native stop → idle path (kill switch untouched). The portal
      // toast below replaces the redundant kill-switch notice.
      await disconnect(notifyKillSwitch: false);

      // WR-04: disconnect() advances the generation and awaits a real native
      // stop. If a newer attempt started during that await, it owns the UI and
      // no stale portal toast (or retry callback bound to it) may be emitted.
      // The pre-await guard alone cannot see a generation bumped mid-stop.
      if (generation + 1 != _generation || state.phase != ConnPhase.idle) {
        return;
      }

      final toast = errorToastFor(ErrorCode.captivePortal);
      ref.read(connectionToastProvider)(ErrorToast(
        toast.message,
        retry: true,
        // 23-UI-REVIEW: keep the frozen warning accent on the rebuilt toast.
        warning: toast.warning,
        // IN-01: the snack-bar action re-runs the same failed connect.
        action: () => unawaited(retryLastAction()),
      ));
    } on Object {
      // Fail open: a probe failure never emits a toast or changes the FSM.
    }
  }

  /// Dispatches one whitelisted crash event. Only stable codes and durations
  /// cross this boundary (T-23-12); a reporter failure never changes FSM
  /// behaviour and no raw error text is ever logged.
  Future<void> _emitCrashEvent(
    String name, {
    required Map<String, Object?> fields,
  }) async {
    try {
      await ref.read(crashReporterProvider).event(name, fields: fields);
    } on Object {
      // Deliberately silent — crash reporting is best-effort and secret-free.
    }
  }

  /// Maps a start failure to the next bounded retry, except for terminal auth
  /// and permission codes which must surface their fixed RU toast at once.
  void _handleStartFailure(
    String code,
    String reason,
    int generation,
    void Function()? onFailure, {
    int retryAfterSec = 0,
  }) {
    if (generation != _generation) return;
    // A platform without a tunnel implementation cannot recover by retrying.
    const terminal = <String>{
      "no_active_key",
      "auth_failed",
      "permission_denied",
      "vpn_unsupported",
    };
    if (onFailure != null && !terminal.contains(code)) {
      // A bounded backoff owns the retry; no toast is emitted here.
      onFailure();
      return;
    }
    _fail(
      _safeBridgeCode(code),
      reason: reason,
      retryAfterSec: retryAfterSec,
    );
  }

  /// D-15/REQ-PING-05: a genuine network change while connected invalidates
  /// the phase-19 ping cache, reselects by RTT and re-runs the SAME FSM with
  /// one fixed toast. VPN-only self-changes never reach this method.
  Future<void> reconnect() async {
    if (state.phase != ConnPhase.connected) return;
    final generation = ++_generation;
    final tab = ref.read(currentTabProvider);

    // A live tunnel owns the only libbox service: a no-TUN URLTest cannot
    // start and a TCP connect through the tun is answered locally by the
    // gVisor netstack (1–6 ms). Stop the old tunnel first so the reselection
    // measures the real new network, then run the SAME FSM.
    _transition(ConnPhase.disconnecting, reason: "network_change_restart");
    if (!await _awaitStop(generation)) return;
    if (generation != _generation) return;

    _transition(ConnPhase.pinging, reason: "network_changed");
    // Selection and current_tab are deliberately preserved by the DAO (D-11).
    await ref.read(pingDaoProvider).clearPingCacheAndLastGood();
    ref.invalidate(pingCacheProvider(tab));
    if (generation != _generation) return;

    final ConnectOutcome outcome;
    try {
      outcome = await ref.read(connectControllerProvider.notifier).connect(
            tab,
            auto: true,
          );
    } on Object {
      if (generation == _generation) {
        _fail("unreachable", reason: "reconnect_selection_error");
      }
      return;
    }
    if (generation != _generation) return;

    if (!outcome.ok) {
      _fail(
        outcome.blocked ? "no_active_key" : "unreachable",
        reason: "reconnect_selection_failed",
      );
      return;
    }
    final serverId = outcome.serverId;
    if (serverId == null || serverId.isEmpty) {
      _fail("config_invalid", reason: "reconnect_missing_server_id");
      return;
    }

    // The server MAY change; persist it before any native restart so the next
    // connect uses the reselected server (Pitfall 5).
    await ref.read(selectionProvider(tab).notifier).select(serverId);
    if (generation != _generation) return;

    // Exactly one toast per network change, not per FSM transition.
    ref
        .read(connectionToastProvider)
        (errorToastFor(ErrorCode.networkChanged));

    _transition(
      ConnPhase.disconnecting,
      reason: "network_change_restart",
      serverId: serverId,
    );
    if (!await _awaitStop(generation)) return;
    if (generation != _generation) return;

    // Refetch /config for the possibly-new serverId: D-03's per-request key
    // gate turns a key that expired mid-tunnel into `no_active_key` → error.
    await _startTunnel(
      serverId,
      generation,
      reason: "network_change_connecting",
      completionReason: "network_change_tunnel_up",
    );
  }

  /// A native core stop / status-probe signal (D-18). Dart cannot catch a
  /// native abort, so this callback is the only crash input — no simulated
  /// crash, timer or `sleep` is ever created here.
  Future<void> handleCoreStopped() async {
    if (state.phase != ConnPhase.connected) return;
    final serverId = state.serverId;
    if (serverId == null || serverId.isEmpty) return;

    final generation = ++_generation;
    _transition(ConnPhase.disconnecting, reason: "core_stopped");
    if (!await _awaitStop(generation)) return;
    if (generation != _generation) return;
    // Keep serverId so a retry can restart without a new selection round.
    _transition(
      ConnPhase.idle,
      reason: "core_stopped_cleanup",
      serverId: serverId,
    );
    _scheduleCoreRetry(serverId);
  }

  /// Schedules the next bounded retry; terminal failure emits the fixed toast.
  void _scheduleCoreRetry(String serverId) {
    ref.read(restartBackoffProvider).schedule(
          onRetry: () => unawaited(_restartCore(serverId)),
          onExhausted: () =>
              _fail("core_stopped", reason: "core_stopped_exhausted"),
        );
  }

  /// Re-runs the same `connecting` path through the bridge with a fresh
  /// generation token; a failed retry feeds the next bounded delay.
  Future<void> _restartCore(String serverId) async {
    // A failed retry leaves the FSM in `connecting`; it is still retryable.
    if (state.phase != ConnPhase.idle &&
        state.phase != ConnPhase.connecting) {
      return;
    }
    final generation = ++_generation;
    await _startTunnel(
      serverId,
      generation,
      reason: "core_restart",
      completionReason: "core_restart_tunnel_up",
      onFailure: () => _scheduleCoreRetry(serverId),
    );
  }

  /// Real connectivity event from [connectionReconnectListenerProvider]. The
  /// first event seeds the baseline; a set-equal event is not a change; a
  /// VPN-only delta is the tunnel reporting itself; every other delta is
  /// debounced and reconnects only while `connected`.
  void onConnectivityChanged(List<ConnectivityResult> results) {
    final previous = _lastConnectivity;
    _lastConnectivity = results;
    if (previous == null) return;
    if (_sameResults(previous, results)) return;
    if (_vpnOnly(previous, results)) return;
    if (state.phase != ConnPhase.connected) return;

    _reconnectDebounce?.cancel();
    _reconnectDebounce = ref.read(reconnectDebounceTimerProvider)(
      ConnectivityConfig.debounceDuration,
      () {
        _reconnectDebounce = null;
        unawaited(reconnect());
      },
    );
  }

  /// Order-independent comparison of two full result sets.
  static bool _sameResults(
    List<ConnectivityResult> left,
    List<ConnectivityResult> right,
  ) {
    final a = left.toSet();
    final b = right.toSet();
    return a.length == b.length && a.every(b.contains);
  }

  /// True when dropping `vpn` (and the no-interface sentinel `none`) makes the
  /// two sets equal — i.e. the only change is the VPN interface itself.
  static bool _vpnOnly(
    List<ConnectivityResult> previous,
    List<ConnectivityResult> current,
  ) {
    Set<ConnectivityResult> realInterfaces(
      List<ConnectivityResult> results,
    ) =>
        results
            .where(
              (result) =>
                  result != ConnectivityResult.vpn &&
                  result != ConnectivityResult.none,
            )
            .toSet();
    final a = realInterfaces(previous);
    final b = realInterfaces(current);
    return a.length == b.length && a.every(b.contains);
  }

  /// Maps a bridge code to the stable vocabulary (no raw platform text).
  String _safeBridgeCode(String code) {
    const allowed = <String>{
      "permission_denied",
      "revoked",
      "auth_failed",
      "no_active_key",
      "unreachable",
      "config_invalid",
      "core_stopped",
      "vpn_unsupported",
    };
    return allowed.contains(code) ? code : "config_invalid";
  }

  /// Enters `error` with a stable [code]; never a raw message. The matching
  /// fixed RU toast and `{code,state,durationMs}` log are emitted here too.
  void _fail(String code, {required String reason, int retryAfterSec = 0}) {
    _transition(ConnPhase.error, reason: reason, errorCode: code);
    _emitError(code, retryAfterSec: retryAfterSec);
  }

  /// Emits only a stable-code toast and a structured, secret-free log.
  ///
  /// A bounded positive [retryAfterSec] selects the frozen «Повторить через N с»
  /// copy from [retryAfterToast]; every other failure keeps the fixed code
  /// copy. Both paths attach the real retry callback, never raw provider text.
  void _emitError(String code, {int retryAfterSec = 0}) {
    final errorCode = errorCodeFrom(_safeBridgeCode(code));
    ref.read(connectionErrorLogProvider)(
      connectionErrorFields(errorCode, state.phase.name),
    );
    // The logged field set stays exactly {code,state,durationMs}; the bounded
    // interval is UI copy only and is never interpolated into a log payload.
    final toast = retryAfterSec > 0
        ? retryAfterToast(retryAfterSec)
        : errorToastFor(errorCode);
    ref.read(connectionToastProvider)(
      toast.retry
          ? ErrorToast(
              toast.message,
              retry: true,
              warning: toast.warning,
              // IN-01: the snack-bar action re-runs the failed connect.
              action: () => unawaited(retryLastAction()),
            )
          : toast,
    );
  }

  /// Re-runs the last failed attempt with its original tab/server (IN-01).
  /// No new selection round is started when a concrete server was chosen.
  Future<void> retryLastAction() async {
    final tab = _lastTab;
    if (tab == null) return;
    final serverId = _lastServerId;
    await connect(tab, auto: serverId == null, manualServerId: serverId);
  }

  /// The only place state is written. Logs exactly `{from,to,reason}`.
  void _transition(
    ConnPhase to, {
    required String reason,
    String? serverId,
    DateTime? connectedAt,
    int? rtt,
    String? ip,
    int? down,
    int? up,
    String? errorCode,
  }) {
    final from = state.phase;
    ref.read(connectionTransitionLogProvider)(<String, Object?>{
      "from": from.name,
      "to": to.name,
      "reason": reason,
    });
    // The watchdog only exists while a tunnel is up; any other transition ends
    // it (and prevents a late probe from touching an idle/error state).
    if (to != ConnPhase.connected) {
      _stopEntitlementWatch();
    }
    // Build explicitly: freezed nullable copyWith cannot distinguish "clear"
    // from "unchanged", so every transition states the safe fields it carries.
    state = ConnectionState(
      phase: to,
      serverId: serverId,
      connectedAt: connectedAt,
      rtt: rtt,
      ip: ip,
      down: down ?? 0,
      up: up ?? 0,
      errorCode: errorCode,
    );
  }
}
