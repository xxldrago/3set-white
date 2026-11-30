import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/theme.dart';
import 'package:mobile/core/auth/auth_notifier.dart' show authNotice;
import 'package:mobile/core/auth/auth_state.dart';
import 'package:mobile/features/auth/providers.dart';
import 'package:mobile/features/auth/widgets/auth_form.dart';
import 'package:mobile/features/auth/widgets/error_toast.dart';
import 'package:url_launcher/url_launcher.dart';

/// 23.5 / T-23-10: the one published privacy URL. Fixed by CONTEXT; the nginx
/// rewrite already serves it. Never assembled from user input.
const String privacyPolicyUrl = 'https://3set.online/privacy';

/// Fixed failure copy — a raw exception or platform message is never rendered.
const String privacyLaunchErrorText =
    'Не удалось открыть политику конфиденциальности.';

/// Injectable launcher seam so widget tests never open a real browser.
typedef PrivacyUrlLauncher = Future<bool> Function(Uri uri);

/// Production launcher over the already-declared `url_launcher` dependency.
final Provider<PrivacyUrlLauncher> privacyUrlLauncherProvider =
    Provider<PrivacyUrlLauncher>((ref) {
  return (Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
});

/// Registration screen with email/password.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  bool _isLoading = false;

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _handleRegister(String email, String password, String? confirmPassword) async {
    setState(() => _isLoading = true);

    try {
      final authNotifier = ref.read(authNotifierProviderForUI);
      final result = await authNotifier.register(email, password);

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
      // A caught exception can carry provider/transport text; only the frozen
      // allowlisted notice is user-visible (23-UI-REVIEW Pillar 1).
      if (!mounted) return;
      showErrorToast(context, authNotice('internal'));
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _navigateToLogin() {
    context.go('/auth');
  }

  /// 23.5 / T-23-10: open the fixed published URL through the injectable seam.
  /// On failure only fixed Russian copy is shown — never the raw exception.
  Future<void> _openPrivacy() async {
    final uri = Uri.parse(privacyPolicyUrl);
    try {
      final launched = await ref.read(privacyUrlLauncherProvider)(uri);
      if (!launched && mounted) {
        showErrorToast(context, privacyLaunchErrorText);
      }
    } catch (_) {
      if (mounted) {
        showErrorToast(context, privacyLaunchErrorText);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Регистрация'),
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
                  // Logo/Icon — dark prototype surface with teal accent.
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: AppTheme.surface2,
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      border: Border.all(color: AppTheme.line),
                    ),
                    child: const Icon(
                      Icons.person_add_outlined,
                      size: 44,
                      color: AppTheme.teal,
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Title
                  Text(
                    'Создать аккаунт',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),

                  // Subtitle
                  Text(
                    'Зарегистрируйтесь в 3set VPN',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 32),

                  // Auth form on a prototype card.
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      border: Border.all(color: AppTheme.line),
                    ),
                    child: AuthForm(
                      isLogin: false,
                      isLoading: _isLoading,
                      submitLabel: 'Зарегистрироваться',
                      toggleLabel: 'Войти',
                      onSubmit: _handleRegister,
                      onToggleAuthMode: _navigateToLogin,
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 23.5 / T-23-10: real tappable privacy link. The stub
                  // sentence is gone; only the fixed published URL is opened.
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Нажимая «Зарегистрироваться», вы принимаете ',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      // 23-UI-REVIEW: a legally relevant control needs a real
                      // 48 dp hit target and an explicit accessible label.
                      Semantics(
                        label: 'политика конфиденциальности',
                        child: InkWell(
                          onTap: _openPrivacy,
                          child: ConstrainedBox(
                            constraints:
                                const BoxConstraints(minHeight: 48, minWidth: 48),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 12,
                                horizontal: 4,
                              ),
                              child: Text(
                                'политику конфиденциальности',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppTheme.teal,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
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