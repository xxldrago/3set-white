import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/features/auth/screens/telegram_wait_screen.dart';
import 'package:mobile/main.dart' as app;
import 'package:url_launcher_platform_interface/link.dart' show LinkDelegate;
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// UAT #18/4 against a real local backend: tap «Войти через Telegram» → the app
/// gets a nonce and would open `t.me/set3vpn_bot?start=nonce_<nonce>` → Telegram
/// presses Start → the app's poll flips 202 → 200 → home.
///
/// Telegram itself is not installed on the simulator, so the hand-off is split
/// at the real boundary: the t.me URL is captured instead of opened, and one
/// real Telegram `Update` (`/start nonce_…`) is POSTed to the real bot webhook
/// with the real secret header. Everything else is production code: the nonce
/// route, the bot's `/start` handler, `bindMobileNonce`, the poll route and the
/// app's DeepLinkHandler/AuthNotifier.
///
///   node /tmp/telegram-stub.mjs   # stands in for api.telegram.org
///   DATABASE_URL=… BOT_MODE=webhook WEBHOOK_SECRET=uat18-local-secret \
///     TELEGRAM_API_ROOT=http://127.0.0.1:3199 npx next start -p 3200
///   flutter test integration_test/uat4_telegram_local_test.dart \
///     -d <simulator> --dart-define=API_BASE_URL=http://localhost:3200
const String _backend = 'http://localhost:3200';
const String _webhookSecret = 'uat18-local-secret';
const int _telegramId = 900000001;

/// Records the t.me hand-off instead of leaving the app for a browser.
class _RecordingUrlLauncher extends UrlLauncherPlatform {
  final List<String> opened = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async => true;

  @override
  Future<bool> supportsCloseForMode(PreferredLaunchMode mode) async => true;

  @override
  Future<void> closeWebView() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('UAT4: Telegram deep-link login via the real bot webhook', (
    WidgetTester tester,
  ) async {
    // Start from a signed-out app so the button (not a restored session) drives.
    await SecureStorage.instance.storage.deleteAll();

    final launcher = _RecordingUrlLauncher();
    UrlLauncherPlatform.instance = launcher;

    app.main();

    await _waitFor(
      tester,
      find.text('Войти через Telegram'),
      const Duration(seconds: 90),
    );

    final telegramButton = find.text('Войти через Telegram');
    await tester.ensureVisible(telegramButton);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(telegramButton);

    await _waitFor(
      tester,
      find.byType(TelegramWaitScreen),
      const Duration(seconds: 60),
    );
    final nonce =
        tester.widget<TelegramWaitScreen>(find.byType(TelegramWaitScreen)).nonce;
    expect(nonce, startsWith('nonce_'));
    debugPrint('DIAG telegram nonce length=${nonce.length}');

    // The app opened (would have opened) exactly this bot deep link.
    final expectedDeepLink = 'https://t.me/set3vpn_bot?start=$nonce';
    expect(
      launcher.opened,
      contains(expectedDeepLink),
      reason: 'opened=${launcher.opened.map((u) => u.split('?').first).toList()}',
    );

    final dio = Dio(
      BaseOptions(baseUrl: _backend, validateStatus: (_) => true),
    );
    final webhook = await dio.post<dynamic>(
      '/api/telegram/webhook/$_webhookSecret',
      options: Options(
        headers: <String, String>{
          'x-telegram-bot-api-secret-token': _webhookSecret,
        },
      ),
      data: <String, dynamic>{
        'update_id': 400000001,
        'message': <String, dynamic>{
          'message_id': 4101,
          'date': DateTime.now().millisecondsSinceEpoch ~/ 1000,
          'text': '/start $nonce',
          'chat': <String, dynamic>{'id': _telegramId, 'type': 'private'},
          'from': <String, dynamic>{
            'id': _telegramId,
            'is_bot': false,
            'first_name': 'Uat',
          },
          'entities': <Map<String, dynamic>>[
            <String, dynamic>{'offset': 0, 'length': 6, 'type': 'bot_command'},
          ],
        },
      },
    );
    expect(webhook.statusCode, 200, reason: 'webhook body=${webhook.data}');

    // Polling resolves on its own 3s tick: no user action in between.
    await _waitFor(
      tester,
      find.text('Простой VPN'),
      const Duration(seconds: 90),
    );
    expect(find.text('Добро пожаловать'), findsNothing);

    final access = await SecureStorage.instance.storage.read(key: 'access_token');
    final refresh =
        await SecureStorage.instance.storage.read(key: 'refresh_token');
    final userId = await SecureStorage.instance.storage.read(key: 'user_id');
    expect(access, isNotNull);
    expect(refresh, isNotNull);
    expect(userId, isNotEmpty);
    debugPrint(
      'DIAG telegram login landed on home: access=${access!.length} '
      'refresh=${refresh!.length} userId=$userId',
    );
  });
}

Future<void> _waitFor(
  WidgetTester tester,
  Finder finder,
  Duration timeout,
) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 200));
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
