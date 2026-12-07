import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/theme.dart';
import 'package:mobile/core/auth/password_reset.dart';
import 'package:mobile/features/auth/widgets/error_toast.dart';

/// Collects an email and asks the backend to send a password-reset link.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _emailController = TextEditingController();
  String? _emailError;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  bool _validate() {
    final value = _emailController.text.trim();
    String? error;
    if (value.isEmpty) {
      error = 'Введите email';
    } else if (!RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,}$').hasMatch(value)) {
      error = 'Неверный формат email';
    }
    setState(() => _emailError = error);
    return error == null;
  }

  Future<void> _submit() async {
    if (_isLoading || !_validate()) return;
    final email = _emailController.text.trim();
    setState(() => _isLoading = true);
    try {
      final result = await ref.read(passwordResetServiceProvider).request(email);
      if (!mounted) return;
      if (result.isSent) {
        showSuccessToast(
          context,
          passwordResetRequestMessage(result.outcome),
        );
        context.go('/reset-password');
      } else {
        showErrorToast(
          context,
          passwordResetRequestMessage(
            result.outcome,
            retryAfterSec: result.retryAfterSec,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Восстановление пароля'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: AppTheme.surface2,
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      border: Border.all(color: AppTheme.line),
                    ),
                    child: const Icon(
                      Icons.mark_email_read_outlined,
                      size: 44,
                      color: AppTheme.lime,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Забыли пароль?',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Укажите email аккаунта — мы пришлём ссылку для сброса '
                    'пароля. Ссылка действует один час.',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 32),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      border: Border.all(color: AppTheme.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.done,
                          enabled: !_isLoading,
                          decoration: InputDecoration(
                            labelText: 'Email',
                            hintText: 'user@example.com',
                            prefixIcon: const Icon(
                              Icons.email_outlined,
                              color: AppTheme.muted,
                            ),
                            errorText: _emailError,
                          ),
                          onFieldSubmitted: (_) => _submit(),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: _isLoading ? null : _submit,
                          child: _isLoading
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Отправить ссылку'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _isLoading ? null : () => context.go('/auth'),
                    child: const Text('Вернуться ко входу'),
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
