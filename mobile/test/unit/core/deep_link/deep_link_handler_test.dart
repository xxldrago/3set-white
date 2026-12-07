import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/endpoints.dart';
import 'package:mobile/core/auth/auth_notifier.dart';
import 'package:mobile/core/auth/auth_state.dart';
import 'package:mobile/core/deep_link/deep_link_handler.dart';
import 'package:mobile/core/storage/token_store.dart';
import 'package:mobile/models/auth_models.dart';
import 'package:riverpod/riverpod.dart';

class MockAppLinks extends Mock implements AppLinks {}
class MockDioClient extends Mock implements DioClient {}
class MockDio extends Mock implements Dio {}
class MockResponse extends Mock implements Response {}
class MockTokenStore extends Mock implements TokenStore {}
class MockAuthNotifier extends Mock implements AuthNotifier {}

void main() {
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
    registerFallbackValue(
      AsyncData<AuthState>(const AuthState.unauthenticated()),
    );
  });

  group('DeepLinkHandler', () {
    late MockAppLinks mockAppLinks;
    late MockDioClient mockDioClient;
    late MockDio mockDio;
    late MockTokenStore mockTokenStore;
    late MockAuthNotifier mockAuthNotifier;
    late DeepLinkHandler handler;
    late StreamController<Uri> linkStreamController;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      
      mockAppLinks = MockAppLinks();
      mockDioClient = MockDioClient();
      mockDio = MockDio();
      mockTokenStore = MockTokenStore();
      mockAuthNotifier = MockAuthNotifier();

      linkStreamController = StreamController<Uri>.broadcast();

      when(() => mockDioClient.dio).thenReturn(mockDio);
      when(() => mockAppLinks.getInitialLink()).thenAnswer((_) async => null);
      when(() => mockAppLinks.uriLinkStream).thenAnswer((_) => linkStreamController.stream);
      when(() => mockTokenStore.saveTokenPair(any())).thenAnswer((_) async {});
      when(() => mockAuthNotifier.restoreSession()).thenAnswer((_) async {});
      when(() => mockAuthNotifier.setError(any())).thenAnswer((_) {});

      // Create handler with mocked AppLinks using internal constructor
      handler = DeepLinkHandler.internal(
        dioClient: mockDioClient,
        tokenStore: mockTokenStore,
        authNotifier: mockAuthNotifier,
        appLinks: mockAppLinks,
      );
    });

    tearDown(() {
      handler.dispose();
      linkStreamController.close();
    });

    group('extractNonce', () {
      test('parses Telegram bot deep link', () {
        final uri = Uri.parse('https://t.me/set3vpn_bot?start=nonce_abc123');
        final nonce = handler.extractNonce(uri);
        expect(nonce, 'nonce_abc123');
      });

      test('parses custom scheme deep link', () {
        final uri = Uri.parse('three-set-vpn://auth?nonce=xyz789');
        final nonce = handler.extractNonce(uri);
        expect(nonce, 'nonce_xyz789');
      });

      test('returns already-prefixed custom scheme nonce verbatim', () {
        final uri = Uri.parse('three-set-vpn://auth?nonce=nonce_xyz789');
        final nonce = handler.extractNonce(uri);
        expect(nonce, 'nonce_xyz789');
      });

      test('returns null for unsupported links', () {
        final uri = Uri.parse('https://example.com/something');
        final nonce = handler.extractNonce(uri);
        expect(nonce, null);
      });

      test('returns null for Telegram link without nonce', () {
        final uri = Uri.parse('https://t.me/set3vpn_bot');
        final nonce = handler.extractNonce(uri);
        expect(nonce, null);
      });

      test('returns null for custom scheme without nonce', () {
        final uri = Uri.parse('three-set-vpn://auth');
        final nonce = handler.extractNonce(uri);
        expect(nonce, null);
      });
    });

    group('password reset links', () {
      const token =
          'e09a1a34e7497eefaa89b7cd016610c39f4fdcb4b21ad9373863be621c44612f';
      late List<String> delivered;
      late DeepLinkHandler resetHandler;

      setUp(() {
        delivered = <String>[];
        resetHandler = DeepLinkHandler.internal(
          dioClient: mockDioClient,
          tokenStore: mockTokenStore,
          authNotifier: mockAuthNotifier,
          appLinks: mockAppLinks,
          onPasswordResetToken: delivered.add,
        );
      });

      tearDown(() => resetHandler.dispose());

      test('extracts the token from the mailed https link', () {
        final link = Uri.parse(
          'https://dash.3set.online/reset/confirm?token=$token',
        );
        expect(resetHandler.extractPasswordResetToken(link), token);
      });

      test('accepts the bare domain and normalizes the token case', () {
        final link = Uri.parse(
          'https://3set.online/reset/confirm?token=${token.toUpperCase()}',
        );
        expect(resetHandler.extractPasswordResetToken(link), token);
      });

      test('ignores non-https, foreign hosts and other paths', () {
        expect(
          resetHandler.extractPasswordResetToken(
            Uri.parse('http://dash.3set.online/reset/confirm?token=$token'),
          ),
          null,
        );
        expect(
          resetHandler.extractPasswordResetToken(
            Uri.parse('https://example.com/reset/confirm?token=$token'),
          ),
          null,
        );
        expect(
          resetHandler.extractPasswordResetToken(
            Uri.parse('https://dash.3set.online/signup?token=$token'),
          ),
          null,
        );
      });

      test('rejects a missing or malformed token', () {
        expect(
          resetHandler.extractPasswordResetToken(
            Uri.parse('https://dash.3set.online/reset/confirm'),
          ),
          null,
        );
        expect(
          resetHandler.extractPasswordResetToken(
            Uri.parse('https://dash.3set.online/reset/confirm?token=abc'),
          ),
          null,
        );
      });

      test('delivers the token without starting Telegram polling', () {
        resetHandler.handleDeepLink(
          Uri.parse('https://dash.3set.online/reset/confirm?token=$token'),
        );

        expect(delivered, <String>[token]);
        expect(resetHandler.isPolling, false);
      });
    });

    group('startListening', () {
      test('cold start deep link triggers polling', () async {
        final coldStartUri = Uri.parse('https://t.me/set3vpn_bot?start=nonce_cold123');
        when(() => mockAppLinks.getInitialLink()).thenAnswer((_) async => coldStartUri);

        final response = MockResponse();
        when(() => response.statusCode).thenReturn(202);
        when(() => mockDio.get(
          Endpoints.telegramPoll,
          queryParameters: {'nonce': 'nonce_cold123'},
        )).thenAnswer((_) async => response);

        // Create new handler with cold start
        final coldHandler = DeepLinkHandler.internal(
          dioClient: mockDioClient,
          tokenStore: mockTokenStore,
          authNotifier: mockAuthNotifier,
          appLinks: mockAppLinks,
        );

        await coldHandler.startListening();
        await Future.delayed(const Duration(milliseconds: 100));

        expect(coldHandler.isPolling, true);
        expect(coldHandler.currentNonce, 'nonce_cold123');

        coldHandler.dispose();
      });

      test('runtime deep link triggers polling', () async {
        final response = MockResponse();
        when(() => response.statusCode).thenReturn(202);
        when(() => mockDio.get(
          Endpoints.telegramPoll,
          queryParameters: {'nonce': 'nonce_runtime456'},
        )).thenAnswer((_) async => response);

        await handler.startListening();
        
        // Emit a deep link
        linkStreamController.add(Uri.parse('three-set-vpn://auth?nonce=nonce_runtime456'));
        await Future.delayed(const Duration(milliseconds: 100));

        expect(handler.isPolling, true);
        expect(handler.currentNonce, 'nonce_runtime456');
      });
    });

    group('polling', () {
      test('polling on 200 saves tokens and triggers restore', () async {
        // Create response objects upfront
        final response202 = MockResponse();
        when(() => response202.statusCode).thenReturn(202);

        final response200 = MockResponse();
        when(() => response200.statusCode).thenReturn(200);
        when(() => response200.data).thenReturn({
          'tokenPair': {
            'accessToken': 'access_123',
            'refreshToken': 'refresh_456',
            'expiresIn': 900,
          },
        });

        int pollCount = 0;
        when(() => mockDio.get(
          Endpoints.telegramPoll,
          queryParameters: any(named: 'queryParameters'),
        )).thenAnswer((_) async {
          pollCount++;
          if (pollCount == 1) {
            return response202;
          } else {
            return response200;
          }
        });

        await handler.startListening();
        linkStreamController.add(Uri.parse('three-set-vpn://auth?nonce=test_nonce'));
        await Future.delayed(const Duration(milliseconds: 100));

        // Wait for both polls to complete (immediate + timer)
        await Future.delayed(const Duration(milliseconds: 3500));

        verify(() => mockTokenStore.saveTokenPair(any())).called(1);
        verify(() => mockAuthNotifier.restoreSession()).called(1);
        expect(handler.isPolling, false);
      });

      test('polling on 410 stops and sets error', () async {
        final response = MockResponse();
        when(() => response.statusCode).thenReturn(410);
        when(() => mockDio.get(
          Endpoints.telegramPoll,
          queryParameters: {'nonce': 'nonce_expired_nonce'},
        )).thenAnswer((_) async => response);

        await handler.startListening();
        linkStreamController.add(Uri.parse('three-set-vpn://auth?nonce=expired_nonce'));
        await Future.delayed(const Duration(milliseconds: 100));

        expect(handler.isPolling, false);
        // Verify error state was set on AuthNotifier
        verify(() => mockAuthNotifier.setError(any())).called(1);
      });

      test('polling on 409 stops and sets error', () async {
        final dioError = DioException(
          requestOptions: RequestOptions(path: Endpoints.telegramPoll),
          response: Response(statusCode: 409, requestOptions: RequestOptions(path: Endpoints.telegramPoll)),
          error: 'Conflict',
        );

        when(() => mockDio.get(
          Endpoints.telegramPoll,
          queryParameters: {'nonce': 'nonce_used_nonce'},
        )).thenThrow(dioError);

        await handler.startListening();
        linkStreamController.add(Uri.parse('three-set-vpn://auth?nonce=used_nonce'));
        await Future.delayed(const Duration(milliseconds: 100));

        expect(handler.isPolling, false);
        verify(() => mockAuthNotifier.setError(any())).called(1);
      });

      test('cancelPolling stops polling and sets error', () async {
        final response = MockResponse();
        when(() => response.statusCode).thenReturn(202);
        when(() => mockDio.get(
          Endpoints.telegramPoll,
          queryParameters: {'nonce': 'nonce_cancel_test'},
        )).thenAnswer((_) async => response);

        await handler.startListening();
        linkStreamController.add(Uri.parse('three-set-vpn://auth?nonce=cancel_test'));
        await Future.delayed(const Duration(milliseconds: 100));

        expect(handler.isPolling, true);

        handler.cancelPolling();

        expect(handler.isPolling, false);
        verify(() => mockAuthNotifier.setError(any())).called(1);
      });
    });

    group('properties', () {
      test('isPolling returns false initially', () {
        expect(handler.isPolling, false);
      });

      test('currentNonce returns null initially', () {
        expect(handler.currentNonce, null);
      });

      test('pollAttempts returns 0 initially', () {
        expect(handler.pollAttempts, 0);
      });
    });
  });
}