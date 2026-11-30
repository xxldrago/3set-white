import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/main.dart' as app;

/// UAT #3 against a real local backend: a fresh app process must restore the
/// session persisted by `uat2b_login_local_test.dart` and land on home without
/// asking for the password again.
///
///   flutter test integration_test/uat3_restore_local_test.dart \
///     -d <simulator> --dart-define=API_BASE_URL=http://localhost:3200
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('UAT3: relaunch restores the session straight to home', (
    WidgetTester tester,
  ) async {
    final access = await SecureStorage.instance.storage.read(key: 'access_token');
    final refresh = await SecureStorage.instance.storage.read(key: 'refresh_token');
    final userId = await SecureStorage.instance.storage.read(key: 'user_id');
    debugPrint(
      'DIAG relaunch tokens: access=${access?.length ?? -1} '
      'refresh=${refresh?.length ?? -1} userId=$userId',
    );

    app.main();

    final deadline = DateTime.now().add(const Duration(seconds: 90));
    while (DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 200));
      if (find.text('Простой VPN').evaluate().isNotEmpty) break;
    }

    final texts = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data)
        .whereType<String>()
        .toList();

    expect(find.text('Простой VPN'), findsOneWidget, reason: 'texts=$texts');
    expect(find.text('Добро пожаловать'), findsNothing, reason: 'texts=$texts');
  });
}
