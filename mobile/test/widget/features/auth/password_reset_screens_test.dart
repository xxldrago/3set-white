import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/theme.dart';
import 'package:mobile/core/auth/password_reset.dart';
import 'package:mobile/features/auth/screens/forgot_password_screen.dart';
import 'package:mobile/features/auth/screens/reset_password_screen.dart';
import 'package:mobile/features/auth/widgets/error_toast.dart';

const String _token = '0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef';

class FakePasswordResetService extends PasswordResetService {
  FakePasswordResetService({
    this.requestResult =
        const PasswordResetRequestResult(PasswordResetRequestOutcome.sent),
    this.confirmOutcome = PasswordResetConfirmOutcome.done,
  }) : super(dio: Dio());

  final PasswordResetRequestResult requestResult;
  final PasswordResetConfirmOutcome confirmOutcome;

  String? requestedEmail;
  String? confirmedToken;
  String? confirmedPassword;

  @override
  Future<PasswordResetRequestResult> request(String email) async {
    requestedEmail = email;
    return requestResult;
  }

  @override
  Future<PasswordResetConfirmOutcome> confirm({
    required String token,
    required String newPassword,
  }) async {
    confirmedToken = token;
    confirmedPassword = newPassword;
    return confirmOutcome;
  }
}

Widget _harness(
  FakePasswordResetService service, {
  String initialLocation = '/forgot-password',
}) {
  return ProviderScope(
    overrides: [passwordResetServiceProvider.overrideWithValue(service)],
    child: MaterialApp.router(
      scaffoldMessengerKey: ErrorToastService.scaffoldMessengerKey,
      theme: AppTheme.dark,
      routerConfig: GoRouter(
        initialLocation: initialLocation,
        routes: [
          GoRoute(
            path: '/auth',
            builder: (_, __) => const Scaffold(body: Text('Login placeholder')),
          ),
          GoRoute(
            path: '/forgot-password',
            builder: (_, __) => const ForgotPasswordScreen(),
          ),
          GoRoute(
            path: '/reset-password',
            builder: (_, state) => ResetPasswordScreen(
              initialToken: state.uri.queryParameters['token'],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Scrolls [finder] into the test viewport, then taps it.
Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('ForgotPasswordScreen', () {
    testWidgets('validates empty and malformed email', (tester) async {
      await tester.pumpWidget(_harness(FakePasswordResetService()));
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.text('Отправить ссылку'));
      expect(find.text('Введите email'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'invalid-email');
      await _tapVisible(tester, find.text('Отправить ссылку'));
      expect(find.text('Неверный формат email'), findsOneWidget);
    });

    testWidgets('sends the email and moves on to the token screen',
        (tester) async {
      final service = FakePasswordResetService();
      await tester.pumpWidget(_harness(service));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), ' user@example.com ');
      await _tapVisible(tester, find.text('Отправить ссылку'));

      expect(service.requestedEmail, 'user@example.com');
      expect(find.byType(ResetPasswordScreen), findsOneWidget);
    });

    testWidgets('shows the no-account notice and stays put', (tester) async {
      final service = FakePasswordResetService(
        requestResult: const PasswordResetRequestResult(
          PasswordResetRequestOutcome.noAccount,
        ),
      );
      await tester.pumpWidget(_harness(service));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), 'ghost@example.com');
      await _tapVisible(tester, find.text('Отправить ссылку'));

      expect(find.text('Аккаунт с таким email не найден'), findsOneWidget);
      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    });

    testWidgets('shows the rate-limit notice with the server cooldown',
        (tester) async {
      final service = FakePasswordResetService(
        requestResult: const PasswordResetRequestResult(
          PasswordResetRequestOutcome.rateLimited,
          retryAfterSec: 42,
        ),
      );
      await tester.pumpWidget(_harness(service));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), 'user@example.com');
      await _tapVisible(tester, find.text('Отправить ссылку'));

      expect(
        find.text('Слишком много попыток. Попробуйте через 42 сек'),
        findsOneWidget,
      );
    });
  });

  group('ResetPasswordScreen', () {
    testWidgets('prefills the token from the query parameter', (tester) async {
      await tester.pumpWidget(
        _harness(
          FakePasswordResetService(),
          initialLocation: '/reset-password?token=$_token',
        ),
      );
      await tester.pumpAndSettle();

      final field = tester.widget<TextFormField>(
        find.byType(TextFormField).first,
      );
      expect(field.controller?.text, _token);
    });

    testWidgets('validates token, password length and confirmation',
        (tester) async {
      await tester.pumpWidget(
        _harness(
          FakePasswordResetService(),
          initialLocation: '/reset-password',
        ),
      );
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.text('Сохранить пароль'));
      expect(find.text('Вставьте ссылку или токен из письма'), findsOneWidget);
      expect(find.text('Введите пароль'), findsOneWidget);
      expect(find.text('Введите пароль повторно'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).at(0), 'not-a-token');
      await tester.enterText(find.byType(TextFormField).at(1), '1234567');
      await tester.enterText(find.byType(TextFormField).at(2), '12345678');
      await _tapVisible(tester, find.text('Сохранить пароль'));

      expect(find.text('Неверный формат ссылки или токена'), findsOneWidget);
      expect(
        find.text('Пароль должен быть минимум 8 символов'),
        findsOneWidget,
      );
      expect(find.text('Пароли не совпадают'), findsOneWidget);
    });

    testWidgets('normalizes a pasted link and signs the user back in',
        (tester) async {
      final service = FakePasswordResetService();
      await tester.pumpWidget(
        _harness(service, initialLocation: '/reset-password'),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'https://dash.3set.online/reset/confirm?token=$_token',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'new-password-1');
      await tester.enterText(find.byType(TextFormField).at(2), 'new-password-1');
      await _tapVisible(tester, find.text('Сохранить пароль'));

      expect(service.confirmedToken, _token);
      expect(service.confirmedPassword, 'new-password-1');
      expect(find.text('Login placeholder'), findsOneWidget);
      expect(
        find.text('Пароль изменён. Войдите с новым паролем'),
        findsOneWidget,
      );
    });

    testWidgets('shows the expired-link notice and stays on the screen',
        (tester) async {
      final service = FakePasswordResetService(
        confirmOutcome: PasswordResetConfirmOutcome.expiredToken,
      );
      await tester.pumpWidget(
        _harness(service, initialLocation: '/reset-password?token=$_token'),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(1), 'new-password-1');
      await tester.enterText(find.byType(TextFormField).at(2), 'new-password-1');
      await _tapVisible(tester, find.text('Сохранить пароль'));

      expect(
        find.text('Срок действия ссылки истёк. Запросите новую'),
        findsOneWidget,
      );
      expect(find.byType(ResetPasswordScreen), findsOneWidget);
    });

    testWidgets('offers a new link from the expired-token dead end',
        (tester) async {
      await tester.pumpWidget(
        _harness(
          FakePasswordResetService(),
          initialLocation: '/reset-password?token=$_token',
        ),
      );
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.text('Запросить новую ссылку'));

      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    });
  });

  group('reset token from a deep link', () {
    testWidgets('replaces the prefilled token when a new link arrives',
        (tester) async {
      final service = FakePasswordResetService();
      final first = List<String>.filled(64, 'a').join();
      final second = List<String>.filled(64, 'b').join();

      Widget build(String token) => ProviderScope(
            overrides: [
              passwordResetServiceProvider.overrideWithValue(service),
            ],
            child: MaterialApp(
              theme: AppTheme.dark,
              home: ResetPasswordScreen(initialToken: token),
            ),
          );

      await tester.pumpWidget(build(first));
      expect(find.text(first), findsOneWidget);

      await tester.pumpWidget(build(second));
      await tester.pump();

      expect(find.text(second), findsOneWidget);
      expect(find.text(first), findsNothing);
    });
  });
}
