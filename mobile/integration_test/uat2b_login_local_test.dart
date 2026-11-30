import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/main.dart' as app;

/// UAT #2, second half: a correct email/password login reaches home.
///
/// Runs as its own app launch because after the wrong-password attempt the
/// floating toast stays over the submit button in `uat2_auth_local_test.dart`.
///
///   flutter test integration_test/uat2b_login_local_test.dart \
///     -d <simulator> --dart-define=API_BASE_URL=http://localhost:3200
///
/// The account is created by `uat2_auth_local_test.dart`; this launch ends
/// authenticated so `uat3_restore_local_test.dart` can prove session restore.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const email = 'uat18-local@example.com';
  const password = 'uatpassword123';

  testWidgets('UAT2b: correct password logs in and lands on home', (
    WidgetTester tester,
  ) async {
    app.main();

    await waitFor(tester, find.text('Добро пожаловать'), timeout: const Duration(seconds: 90));

    await tester.enterText(find.byType(TextFormField).at(0), email);
    await tester.enterText(find.byType(TextFormField).at(1), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Войти'));

    await waitFor(
      tester,
      find.byTooltip('Купить ключ'),
      timeout: const Duration(seconds: 60),
    );

    // Drain the late isolated-world Drift query from CurrentTabNotifier._loadPersisted
    // (PingCacheDao.getCurrentTab) before teardown closes the DB channel.
    await tester.pump(const Duration(milliseconds: 500));
  });
}

Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  final texts = find
      .byType(Text)
      .evaluate()
      .map((e) => (e.widget as Text).data)
      .whereType<String>()
      .toList();
  throw TestFailure('Timed out waiting for $finder. Texts on screen: $texts');
}
