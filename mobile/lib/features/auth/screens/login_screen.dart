import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/theme.dart';
import 'package:mobile/core/auth/auth_notifier.dart' show authNotice;
import 'package:mobile/core/auth/auth_state.dart';
import 'package:mobile/features/auth/providers.dart';
import 'package:mobile/features/auth/widgets/auth_form.dart';
import 'package:mobile/features/auth/widgets/error_toast.dart';

/// Login screen with email/password and Telegram authentication.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _isLoading = false;
  bool _isRetrying = false;

  @override
  void dispose() {
    super.dispose();
  }

  /// Retries the deferred session restore on demand.
  Future<void> _retryRestore() async {
    if (_isRetrying) return;
    setState(() => _isRetrying = true);
    try {
      await ref.read(authNotifierProviderForUI).restoreSession();
    } finally {
      if (mounted) setState(() => _isRetrying = false);
    }
  }

  Future<void> _handleLogin(String email, String password, String? _) async {
    setState(() => _isLoading = true);

    try {
      final authNotifier = ref.read(authNotifierProviderForUI);
      final result = await authNotifier.login(email, password);

      if (!mounted) return;

      result.maybeWhen(
        authenticated: (_, __) {
          if (context.mounted) {
            context.go('/');
          }
        },
        error: (message) {
          showErrorToast(context, message);
        },
        orElse: () {},
      );
    } catch (_) {
      // Only the frozen allowlisted notice is user-visible; a raw exception
      // can carry a URL, token or provider fragment (23-UI-REVIEW Pillar 1).
      if (!mounted) return;
      showErrorToast(context, authNotice('internal'));
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _handleTelegramAuth() async {
    setState(() => _isLoading = true);

    try {
      final authNotifier = ref.read(authNotifierProviderForUI);
      final nonce = await authNotifier.startTelegramAuth();

      if (nonce != null && mounted) {
        // Navigate to Telegram wait screen with nonce
        if (context.mounted) {
          context.go('/telegram-wait', extra: nonce);
        }
      } else if (mounted) {
        final authState = ref.read(authStateProvider);
        final error = authState.maybeWhen(
          data: (state) => state.maybeWhen(
            error: (message) => message,
            orElse: () => null,
          ),
          orElse: () => null,
        );
        if (error != null && context.mounted) {
          showErrorToast(context, error);
        } else if (context.mounted) {
          showErrorToast(context, authNotice('telegram_unavailable'));
        }
      }
    } catch (_) {
      if (mounted) {
        showErrorToast(context, authNotice('telegram_unavailable'));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _navigateToRegister() {
    context.go('/register');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isOffline = ref.watch(authStateProvider).maybeWhen(
          data: (state) => state.maybeWhen(
            offline: () => true,
            orElse: () => false,
          ),
          orElse: () => false,
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Вход'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Logo/Icon — dark prototype surface with lime accent.
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: AppTheme.surface2,
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      border: Border.all(color: AppTheme.line),
                    ),
                    child: const Icon(
                      Icons.vpn_key,
                      size: 44,
                      color: AppTheme.lime,
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Title
                  Text(
                    'Добро пожаловать',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),

                  // Subtitle
                  Text(
                    'Войдите в свой аккаунт 3set VPN',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 32),

                  // A stored session could not be verified: say so instead of
                  // presenting a bare sign-in form, and offer a retry.
                  if (isOffline) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(color: AppTheme.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.wifi_off,
                                size: 20,
                                color: AppTheme.lime,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Нет соединения',
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Не удалось проверить сохранённую сессию. '
                            'Вход восстановится автоматически, когда появится '
                            'сеть.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton(
                              onPressed: _isRetrying || _isLoading
                                  ? null
                                  : _retryRestore,
                              child: Text(
                                _isRetrying ? 'Проверяем…' : 'Повторить',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Auth form on a prototype card.
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      border: Border.all(color: AppTheme.line),
                    ),
                    child: AuthForm(
                      isLogin: true,
                      isLoading: _isLoading,
                      submitLabel: 'Войти',
                      toggleLabel: 'Зарегистрироваться',
                      onSubmit: _handleLogin,
                      onToggleAuthMode: _navigateToRegister,
                      onTelegramLogin: _handleTelegramAuth,
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Forgot password (stub)
                  TextButton(
                    onPressed: _isLoading ? null : () {
                      showInfoToast(context, 'Функция в разработке');
                    },
                    child: const Text('Забыли пароль?'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}