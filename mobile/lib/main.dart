import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/router.dart';
import 'app/theme.dart';
import "core/payment/payment_resume_listener.dart"
    show paymentResumeListenerProvider;
import "core/notifications/expiry_notification_listener.dart"
    show expiryNotificationListenerProvider;
import "core/settings/auto_connect_listener.dart"
    show autoConnectListenerProvider;
import "core/vpn/connection_notifier.dart"
    show connectionReconnectListenerProvider;
import 'features/auth/providers.dart';
import 'features/auth/widgets/error_toast.dart' show ErrorToastService;
import 'features/servers/providers.dart' show networkPingInvalidationProvider, serverPoolProvider;

/// Main entry point for the 3set VPN mobile app.
/// Sets up ProviderScope, MaterialApp.router with GoRouter and Material 3 theme.
void main() {
  runApp(const ProviderScope(child: App()));
}

/// Root app widget with Riverpod ProviderScope and GoRouter.
class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Instantiate app-level listeners: incoming deep links and the biometric
    // resume gate must exist before the first route is shown.
    ref.watch(deepLinkHandlerProvider);
    ref.watch(resumeBiometricGateProvider);
    // D-11/REQ-PING-05: keep the real connectivity listener alive for the whole
    // app lifetime so a network change clears ping cache + last-good and
    // re-pings the current tab. Without this watch the provider is lazy and
    // the feature never runs in production.
    ref.watch(networkPingInvalidationProvider);
    // D-15/REQ-CONN-08: keep the real connectivity → FSM reconnect listener
    // alive for the whole app lifetime (debounce + VPN-only filter live in the
    // notifier). No bottom navigation is reintroduced.
    ref.watch(connectionReconnectListenerProvider);
    // D-06/REQ-SHOP-06: resume the last pending payment once per launch.
    // Kept in main.dart (not the router) so the WebView route stays side-effect
    // free (T-21-34, router_test.dart).
    ref.watch(paymentResumeListenerProvider);
    // REQ-SET-02: one-shot auto-connect after auth restore + active key. It is
    // deliberately a caller of the existing FSM; no second reconnect path,
    // native rule or kill-switch change is introduced (D-04, D-15 preserved).
    ref.watch(autoConnectListenerProvider);
    // REQ-NOTIF-01: one local expiry listener for the whole app lifetime. It
    // schedules T-7/T-3/T-1 reminders from the server expiry and routes a
    // navigation-only tap to /shop. No FCM, token route or payment effect
    // exists here (D-08).
    ref.watch(expiryNotificationListenerProvider);

    // Warm server list after auth so the servers screen opens with data ready.
    ref.listen(authNotifierProvider, (prev, next) {
      final nextState = next.asData?.value;
      final prevState = prev?.asData?.value;
      final isAuthed =
          nextState?.toString().startsWith('AuthState.authenticated') ?? false;
      final wasAuthed =
          prevState?.toString().startsWith('AuthState.authenticated') ?? false;
      if (!wasAuthed && isAuthed) {
        ref.read(serverPoolProvider);
      }
    });

    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      // Every toast goes through ErrorToastService's global key; without this
      // binding `scaffoldMessengerKey.currentState` is null and every notice
      // (wrong password, no connection, copy failures) is dropped silently.
      scaffoldMessengerKey: ErrorToastService.scaffoldMessengerKey,
      title: '3set VPN',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      routerConfig: router,
      builder: (context, child) => AppTextScalePolicy(child: child),
    );
  }
}

/// Accessibility (22.12): applies the app's dynamic-type policy.
///
/// The platform [TextScaler] is carried through unchanged. The previous
/// 0.8–1.3 upper bound silently rendered a 200% system font setting at 130%,
/// suppressing a real user accessibility preference. Kept as a small widget so
/// the policy is verifiable without booting the router or app-level listeners.
class AppTextScalePolicy extends StatelessWidget {
  /// Creates the policy wrapper around the routed app content.
  const AppTextScalePolicy({required this.child, super.key});

  /// Routed app content.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(textScaler: media.textScaler),
      child: child ?? const SizedBox.shrink(),
    );
  }
}