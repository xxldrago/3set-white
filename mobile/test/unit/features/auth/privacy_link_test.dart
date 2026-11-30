// 23.5 / T-23-10: the registered privacy link opens the fixed published URL
// through an injected launcher seam — no real browser and no raw exception
// text. Pumps the RegisterScreen exactly like register_screen_test.dart.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';

import 'package:mobile/app/theme.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/auth/auth_notifier.dart';
import 'package:mobile/core/storage/token_store.dart';
import 'package:mobile/features/auth/screens/login_screen.dart';
import 'package:mobile/features/auth/screens/register_screen.dart';
import 'package:mobile/features/auth/widgets/error_toast.dart';
import 'package:mobile/models/auth_models.dart';

class MockDioClient extends Mock implements DioClient {}

class MockTokenStore extends Mock implements TokenStore {}

class MockDio extends Mock implements Dio {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      TokenPair(
        accessToken: 'test_access',
        refreshToken: 'test_refresh',
        expiresIn: 900,
        userId: 1,
      ),
    );
    registerFallbackValue(
      User(id: 1, telegramId: null, email: 'test@example.com'),
    );
    registerFallbackValue(Logger());
  });

  ProviderContainer buildContainer({
    required PrivacyUrlLauncher launcher,
  }) {
    final dioClient = MockDioClient();
    final tokenStore = MockTokenStore();
    final dio = MockDio();
    when(() => dioClient.dio).thenReturn(dio);
    when(() => dioClient.tokenStore).thenReturn(tokenStore);
    when(() => tokenStore.hasTokens()).thenAnswer((_) async => false);
    when(() => tokenStore.getAccessTokenNoBiometric())
        .thenAnswer((_) async => null);
    when(() => tokenStore.getRefreshToken()).thenAnswer((_) async => null);
    when(() => tokenStore.getUserId()).thenAnswer((_) async => null);
    when(() => tokenStore.clearAll()).thenAnswer((_) async {});
    when(() => tokenStore.saveTokenPair(any())).thenAnswer((_) async {});
    return ProviderContainer(
      overrides: [
        dioClientProvider.overrideWithValue(dioClient),
        tokenStoreProvider.overrideWithValue(tokenStore),
        privacyUrlLauncherProvider.overrideWithValue(launcher),
      ],
    );
  }

  Widget buildWidget(ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.dark,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.dark,
        scaffoldMessengerKey: ErrorToastService.scaffoldMessengerKey,
        routerConfig: GoRouter(
          initialLocation: '/register',
          routes: [
            GoRoute(
              path: '/auth',
              builder: (context, state) => const LoginScreen(),
            ),
            GoRoute(
              path: '/register',
              builder: (context, state) => const RegisterScreen(),
            ),
            GoRoute(
              path: '/',
              builder: (context, state) =>
                  const Scaffold(body: Text('Home')),
            ),
          ],
        ),
      ),
    );
  }

  const oldStub =
      'Регистрируясь, вы соглашаетесь с условиями использования и политикой конфиденциальности.';

  testWidgets('tapping privacy text launches exactly the published URL',
      (tester) async {
    final launched = <Uri>[];
    final container = buildContainer(
      launcher: (uri) async {
        launched.add(uri);
        return true;
      },
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(buildWidget(container));
    await tester.pumpAndSettle();

    expect(find.text(oldStub), findsNothing);
    expect(find.text('политику конфиденциальности'), findsOneWidget);

    await tester.ensureVisible(find.text('политику конфиденциальности'));
    await tester.tap(find.text('политику конфиденциальности'));
    await tester.pumpAndSettle();

    expect(launched, [Uri.parse('https://3set.online/privacy')]);
  });

  testWidgets('privacy link has an accessible label and a 48dp hit target',
      (tester) async {
    final container = buildContainer(launcher: (uri) async => true);
    addTearDown(container.dispose);

    await tester.pumpWidget(buildWidget(container));
    await tester.pumpAndSettle();

    final labelFinder = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.label == 'политика конфиденциальности',
    );
    expect(labelFinder, findsOneWidget,
        reason: 'privacy link needs a Semantics label');
    final link = find.descendant(
      of: labelFinder,
      matching: find.byType(InkWell),
    );
    expect(link, findsOneWidget);
    expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(link).width, greaterThanOrEqualTo(48));
  });

  testWidgets('launch failure shows fixed copy, never the raw exception',
      (tester) async {
    final container = buildContainer(
      launcher: (uri) async {
        throw StateError('SECRET_RAW_PLATFORM_TEXT');
      },
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(buildWidget(container));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('политику конфиденциальности'));
    await tester.tap(find.text('политику конфиденциальности'));
    await tester.pumpAndSettle();

    expect(find.text(privacyLaunchErrorText), findsOneWidget);
    expect(find.textContaining('SECRET_RAW_PLATFORM_TEXT'), findsNothing);
  });
}
