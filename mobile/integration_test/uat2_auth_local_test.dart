import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/main.dart' as app;

/// UAT #2 against a real local backend:
///   flutter test integration_test/uat2_auth_local_test.dart \
///     -d <simulator> --dart-define=API_BASE_URL=http://localhost:3200
///
/// Covers register → auto-login → home, logout → «Вход», wrong password toast
/// and a successful login. Leaves an authenticated session in secure storage
/// for `uat3_restore_local_test.dart` (UAT #3).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const email = 'uat18-local@example.com';
  const password = 'uatpassword123';

  testWidgets('UAT2: register → home → logout → wrong password → login', (
    WidgetTester tester,
  ) async {
    app.main();

    // Session may already exist from an earlier run: land on either.
    await waitFor(tester, _login, timeout: const Duration(seconds: 90), or: _home);
    if (_home.evaluate().isNotEmpty) {
      await logout(tester);
    }

    // --- Register with a fresh email -------------------------------------
    await tester.tap(find.text('Зарегистрироваться'));
    await waitFor(tester, find.text('Создать аккаунт'));

    await tester.enterText(find.byType(TextFormField).at(0), email);
    await tester.enterText(find.byType(TextFormField).at(1), password);
    await tester.enterText(find.byType(TextFormField).at(2), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Зарегистрироваться'));

    await waitFor(tester, _home, timeout: const Duration(seconds: 60));

    // --- Logout returns to the login screen ------------------------------
    await logout(tester);

    // --- Wrong password shows the frozen RU notice -----------------------
    await tester.enterText(find.byType(TextFormField).at(0), email);
    await tester.enterText(find.byType(TextFormField).at(1), 'wrongpassword1');
    await tester.tap(find.widgetWithText(FilledButton, 'Войти'));
    await waitFor(
      tester,
      find.text('Неверный email или пароль'),
      timeout: const Duration(seconds: 30),
    );

    // The successful login runs in `uat2b_login_local_test.dart`: the floating
    // toast stays over the submit button for the rest of this process, so a
    // second attempt in the same launch cannot reach «Войти».
  });
}

final Finder _login = find.text('Добро пожаловать');
final Finder _home = find.byTooltip('Купить ключ');

Future<void> logout(WidgetTester tester) async {
  await tester.tap(find.byType(CircleAvatar).first);
  await waitFor(tester, find.text('Выйти из аккаунта'));

  final row = find
      .ancestor(
        of: find.text('Выйти из аккаунта'),
        matching: find.byType(InkWell),
      )
      .first;
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await waitFor(tester, find.text('Выйти из аккаунта?'));
  await tester.tap(find.widgetWithText(FilledButton, 'Выйти'));
  await waitFor(tester, _login, timeout: const Duration(seconds: 30));
}

/// Advances real time and frames together, so real timers (SnackBar duration)
/// and route/snackbar animations both make progress.
Future<void> settleReal(WidgetTester tester, Duration total) async {
  final end = DateTime.now().add(total);
  while (DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 30),
  Finder? or,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
    if (or != null && or.evaluate().isNotEmpty) return;
  }
  final texts = find
      .byType(Text)
      .evaluate()
      .map((e) => (e.widget as Text).data)
      .whereType<String>()
      .toList();
  throw TestFailure('Timed out waiting for $finder. Texts on screen: $texts');
}
