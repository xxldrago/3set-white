import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mobile/core/auth/auth_state.dart';
import 'package:mobile/features/auth/providers.dart';
import 'package:mobile/features/auth/screens/forgot_password_screen.dart';
import 'package:mobile/features/auth/screens/login_screen.dart';
import 'package:mobile/features/auth/screens/register_screen.dart';
import 'package:mobile/features/auth/screens/reset_password_screen.dart';
import 'package:mobile/features/auth/screens/telegram_wait_screen.dart';
import 'package:mobile/core/payment/payment_flow.dart';
import 'package:mobile/features/servers/server_pool_screen.dart';
import 'package:mobile/features/shop/shop_screen.dart';

part 'router.g.dart';

/// App router configuration using GoRouter.
/// Routes:
/// - /auth: Login screen
/// - /register: Registration screen
/// - /telegram-wait: Telegram authentication wait screen
/// - /forgot-password: email entry for a password-reset link
/// - /reset-password: new password from the mailed token
/// - /: Main app screen (full prototype server pools, D-15)
/// - /shop: real server-driven Shop Screen (no bottom navigation)
/// - /payment/webview: in-app hosted payment page; the URL is validated https
///   against the configured provider-host allowlist (T-21-06) and is never
///   treated as payment confirmation (status comes from the DB).

/// Signed-out routes: a reset happens before login, so these must not be
/// redirected to `/auth`.
const Set<String> authRoutes = <String>{
  '/auth',
  '/register',
  '/telegram-wait',
  '/forgot-password',
  '/reset-password',
};

/// Auth routes that stay reachable with a valid session: the reset link is
/// opened from the mail and must not bounce a signed-in user home.
const Set<String> signedInAuthRoutes = <String>{
  '/forgot-password',
  '/reset-password',
};

/// Riverpod provider for the GoRouter instance
@riverpod
GoRouter router(Ref ref) {
  return _createRouter(ref);
}

/// Creates the GoRouter with all app routes.
/// This is separated for testability.
GoRouter _createRouter(Ref ref) {
  // Re-evaluate redirects whenever the auth state changes (login, logout,
  // biometric lockout). Without this, GoRouter only redirects on navigation.
  final authRefresh = ValueNotifier<int>(0);
  ref.listen(authNotifierProvider, (_, __) => authRefresh.value++);
  ref.onDispose(authRefresh.dispose);

  return GoRouter(
    initialLocation: '/auth',
    debugLogDiagnostics: true,
    refreshListenable: authRefresh,
    redirect: (context, state) {
      // Read the auth notifier directly, not the derived `authStateProvider`:
      // this redirect runs synchronously from the router's refreshListenable,
      // i.e. before Riverpod has recomputed derived providers. Going through
      // the derived provider therefore returned the previous (loading) value
      // and left a restored session stuck on /auth (UAT #3, gap G-18-3).
      final authState = ref.read(authNotifierProvider);
      final resolved = authState.maybeWhen(
        data: (s) => s,
        orElse: () => const AuthState.loading(),
      );
      final isAuthenticated = resolved.maybeWhen(
        authenticated: (_, __) => true,
        orElse: () => false,
      );
      // Tokens exist but restore was deferred (network/error). Keep the user in
      // the app instead of bouncing to /auth on resume/purchase return.
      final hasDeferredSession = resolved.maybeWhen(
        offline: () => true,
        error: (_) => true,
        orElse: () => false,
      );
      final isUnauthenticated = resolved.maybeWhen(
        unauthenticated: () => true,
        orElse: () => false,
      );
      final isAuthRoute = authRoutes.contains(state.matchedLocation);

      // If authenticated (or session restore deferred) and on auth routes,
      // redirect to home — except the reset screens, which a valid session
      // must not swallow.
      if ((isAuthenticated || hasDeferredSession) && isAuthRoute) {
        if (!signedInAuthRoutes.contains(state.matchedLocation)) return '/';
      }

      // Only redirect to auth when we KNOW the session is gone.
      // Loading/offline/error must not log the user out on transient failures.
      if (isUnauthenticated && !isAuthRoute) {
        return '/auth';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/auth',
        name: 'auth',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        name: 'register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        name: 'forgotPassword',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/reset-password',
        name: 'resetPassword',
        builder: (context, state) {
          // The mail link carries ?token=<hex>; without universal links the
          // user may paste it, so the field also accepts bare tokens.
          final extra = state.extra;
          final token = extra is String && extra.isNotEmpty
              ? extra
              : state.uri.queryParameters['token'];
          return ResetPasswordScreen(initialToken: token);
        },
      ),
      GoRoute(
        path: '/telegram-wait',
        name: 'telegramWait',
        builder: (context, state) {
          final nonce = state.extra as String?;
          if (nonce == null || nonce.isEmpty) {
            return const LoginScreen(); // Fallback
          }
          return TelegramWaitScreen(nonce: nonce);
        },
      ),
      GoRoute(
        path: '/',
        name: 'home',
        builder: (context, state) => const ServerPoolScreen(),
      ),
      GoRoute(
        path: '/shop',
        name: 'shop',
        builder: (context, state) => const ShopScreen(),
      ),
      // D-05/T-21-34: a dedicated in-app page for the server-returned URL.
      // Only an absolute https URL on an allowlisted provider host is rendered,
      // and this route has NO success side effect: a deep-link return can
      // never mark an order CONFIRMED.
      GoRoute(
        path: '/payment/webview',
        name: 'paymentWebView',
        builder: (context, state) {
          final url = state.extra;
          if (url is! String || !PaymentFlow.isHttpsPaymentUrl(url)) {
            return const _UnsafePaymentPage();
          }
          return PaymentWebViewPage(url: url);
        },
      ),
    ],
  );
}

/// Safe fallback for a missing or non-https URL: no navigation to untrusted
/// content, no provider text and no payment-status side effect.
class _UnsafePaymentPage extends StatelessWidget {
  const _UnsafePaymentPage();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text("Оплата")),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  "Не удалось открыть оплату",
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/shop'),
                  child: const Text("В магазин"),
                ),
              ],
            ),
          ),
        ),
      );
}
