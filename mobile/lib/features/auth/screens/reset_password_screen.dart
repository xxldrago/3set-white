import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/theme.dart';
import 'package:mobile/core/auth/password_reset.dart';
import 'package:mobile/features/auth/widgets/error_toast.dart';

/// Sets a new password from the token in the reset email.
///
/// The mail link needs universal links to open the app, so the field accepts
/// both the whole pasted link and the bare token.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.initialToken});

  /// Token pre-filled from a `?token=` query parameter, when present.
  final String? initialToken;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  late final TextEditingController _tokenController;
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  String? _tokenError;
  String? _passwordError;
  String? _confirmError;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _tokenController = TextEditingController(text: widget.initialToken ?? '');
  }

  @override
  void didUpdateWidget(covariant ResetPasswordScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A second link tapped while this screen is already open replaces the
    // token instead of silently keeping the previous one.
    final next = widget.initialToken;
    if (next != null && next.isNotEmpty && next != oldWidget.initialToken) {
      _tokenController.text = next;
      _tokenError = null;
    }
  }

  @override
  void dispose() {
    _tokenController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  bool _validate() {
    String? tokenError;
    String? passwordError;
    String? confirmError;

    final rawToken = _tokenController.text.trim();
    if (rawToken.isEmpty) {
      tokenError = 'Вставьте ссылку или токен из письма';
    } else if (normalizeResetToken(rawToken) == null) {
      tokenError = 'Неверный формат ссылки или токена';
    }

    final password = _passwordController.text;
    if (password.isEmpty) {
      passwordError = 'Введите пароль';
    } else if (password.length < 8) {
      passwordError = 'Пароль должен быть минимум 8 символов';
    }

    final confirm = _confirmController.text;
    if (confirm.isEmpty) {
      confirmError = 'Введите пароль повторно';
    } else if (confirm != password) {
      confirmError = 'Пароли не совпадают';
    }

    setState(() {
      _tokenError = tokenError;
      _passwordError = passwordError;
      _confirmError = confirmError;
    });
    return tokenError == null && passwordError == null && confirmError == null;
  }

  Future<void> _submit() async {
    if (_isLoading || !_validate()) return;
    final token = normalizeResetToken(_tokenController.text);
    if (token == null) return;
    setState(() => _isLoading = true);
    try {
      final outcome = await ref.read(passwordResetServiceProvider).confirm(
            token: token,
            newPassword: _passwordController.text,
          );
      if (!mounted) return;
      if (outcome == PasswordResetConfirmOutcome.done) {
        showSuccessToast(context, passwordResetConfirmMessage(outcome));
        context.go('/auth');
      } else {
        showErrorToast(context, passwordResetConfirmMessage(outcome));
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
        title: const Text('Новый пароль'),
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
                      Icons.lock_reset,
                      size: 44,
                      color: AppTheme.teal,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Новый пароль',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Вставьте ссылку из письма целиком или только токен и '
                    'задайте новый пароль.',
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
                          controller: _tokenController,
                          enabled: !_isLoading,
                          minLines: 1,
                          maxLines: 3,
                          decoration: InputDecoration(
                            labelText: 'Ссылка или токен из письма',
                            prefixIcon: const Icon(
                              Icons.link,
                              color: AppTheme.muted,
                            ),
                            errorText: _tokenError,
                            errorMaxLines: 2,
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          enabled: !_isLoading,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: 'Новый пароль',
                            hintText: 'Минимум 8 символов',
                            prefixIcon: const Icon(
                              Icons.lock_outline,
                              color: AppTheme.muted,
                            ),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () {
                                setState(
                                  () => _obscurePassword = !_obscurePassword,
                                );
                              },
                            ),
                            errorText: _passwordError,
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _confirmController,
                          obscureText: _obscureConfirm,
                          enabled: !_isLoading,
                          textInputAction: TextInputAction.done,
                          decoration: InputDecoration(
                            labelText: 'Подтвердите пароль',
                            prefixIcon: const Icon(
                              Icons.lock_outline,
                              color: AppTheme.muted,
                            ),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscureConfirm
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () {
                                setState(() => _obscureConfirm = !_obscureConfirm);
                              },
                            ),
                            errorText: _confirmError,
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
                              : const Text('Сохранить пароль'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _isLoading
                        ? null
                        : () => context.go('/forgot-password'),
                    child: const Text('Запросить новую ссылку'),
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
