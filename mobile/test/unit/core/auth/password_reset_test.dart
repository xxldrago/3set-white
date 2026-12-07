import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mobile/core/api/endpoints.dart';
import 'package:mobile/core/auth/password_reset.dart';

class MockDio extends Mock implements Dio {}

const String _token = '0123456789abcdef0123456789abcdef'
    '0123456789abcdef0123456789abcdef';

RequestOptions _options([String path = '/x']) => RequestOptions(path: path);

DioException _badResponse(int status, Object? body) => DioException(
      requestOptions: _options(),
      response: Response<Object?>(
        statusCode: status,
        data: body,
        requestOptions: _options(),
      ),
      type: DioExceptionType.badResponse,
    );

void main() {
  group('normalizeResetToken', () {
    test('accepts a bare 64-hex token', () {
      expect(normalizeResetToken(_token), _token);
    });

    test('trims and lowercases', () {
      expect(normalizeResetToken('  ${_token.toUpperCase()} \n'), _token);
    });

    test('extracts the token from a full mail link', () {
      expect(
        normalizeResetToken('https://dash.3set.online/reset/confirm?token=$_token'),
        _token,
      );
    });

    test('strips a bare token= prefix', () {
      expect(normalizeResetToken('token=$_token'), _token);
    });

    test('returns null for garbage', () {
      expect(normalizeResetToken('not-a-token'), isNull);
      expect(normalizeResetToken('abc123'), isNull);
    });

    test('returns null for empty input', () {
      expect(normalizeResetToken(''), isNull);
      expect(normalizeResetToken('   '), isNull);
    });
  });

  group('PasswordResetService.request', () {
    late MockDio dio;
    late PasswordResetService service;

    setUp(() {
      dio = MockDio();
      service = PasswordResetService(dio: dio);
    });

    test('200 → sent and posts a trimmed email body', () async {
      when(
        () => dio.post(
          Endpoints.passwordResetRequest,
          data: any(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => Response<Object?>(
          statusCode: 200,
          data: {'ok': true},
          requestOptions: _options(Endpoints.passwordResetRequest),
        ),
      );

      final result = await service.request('user@example.com');

      expect(result.outcome, PasswordResetRequestOutcome.sent);
      expect(result.isSent, isTrue);
      verify(
        () => dio.post(
          Endpoints.passwordResetRequest,
          data: {'email': 'user@example.com'},
        ),
      ).called(1);
    });

    test('404 → noAccount', () async {
      when(
        () => dio.post(
          Endpoints.passwordResetRequest,
          data: any(named: 'data'),
        ),
      ).thenThrow(_badResponse(404, {'error': 'reset_no_account'}));

      final result = await service.request('ghost@example.com');

      expect(result.outcome, PasswordResetRequestOutcome.noAccount);
      expect(
        passwordResetRequestMessage(result.outcome),
        'Аккаунт с таким email не найден',
      );
    });

    test('429 → rateLimited with the server cooldown', () async {
      when(
        () => dio.post(
          Endpoints.passwordResetRequest,
          data: any(named: 'data'),
        ),
      ).thenThrow(
        _badResponse(429, {'error': 'rate_limited', 'retryAfterSec': 42}),
      );

      final result = await service.request('user@example.com');

      expect(result.outcome, PasswordResetRequestOutcome.rateLimited);
      expect(result.retryAfterSec, 42);
      expect(
        passwordResetRequestMessage(
          result.outcome,
          retryAfterSec: result.retryAfterSec,
        ),
        'Слишком много попыток. Попробуйте через 42 сек',
      );
    });

    test('no response → network', () async {
      when(
        () => dio.post(
          Endpoints.passwordResetRequest,
          data: any(named: 'data'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: _options(),
          type: DioExceptionType.connectionError,
        ),
      );

      final result = await service.request('user@example.com');

      expect(result.outcome, PasswordResetRequestOutcome.network);
    });

    test('500 → failed, never provider text', () async {
      when(
        () => dio.post(
          Endpoints.passwordResetRequest,
          data: any(named: 'data'),
        ),
      ).thenThrow(_badResponse(500, {'error': 'reset_error'}));

      final result = await service.request('user@example.com');

      expect(result.outcome, PasswordResetRequestOutcome.failed);
      expect(
        passwordResetRequestMessage(result.outcome),
        'Не удалось отправить письмо. Повторите',
      );
    });
  });

  group('PasswordResetService.confirm', () {
    late MockDio dio;
    late PasswordResetService service;

    setUp(() {
      dio = MockDio();
      service = PasswordResetService(dio: dio);
    });

    void stub(int status, Object? body) {
      when(
        () => dio.post(
          Endpoints.passwordResetConfirm,
          data: any(named: 'data'),
        ),
      ).thenThrow(_badResponse(status, body));
    }

    test('200 → done and posts token plus password', () async {
      when(
        () => dio.post(
          Endpoints.passwordResetConfirm,
          data: any(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => Response<Object?>(
          statusCode: 200,
          data: {'ok': true},
          requestOptions: _options(Endpoints.passwordResetConfirm),
        ),
      );

      final outcome = await service.confirm(
        token: _token,
        newPassword: 'new-password-1',
      );

      expect(outcome, PasswordResetConfirmOutcome.done);
      verify(
        () => dio.post(
          Endpoints.passwordResetConfirm,
          data: {'token': _token, 'newPassword': 'new-password-1'},
        ),
      ).called(1);
    });

    test('400 reset_invalid → invalidToken', () async {
      stub(400, {'error': 'reset_invalid'});

      expect(
        await service.confirm(token: _token, newPassword: 'new-password-1'),
        PasswordResetConfirmOutcome.invalidToken,
      );
    });

    test('400 reset_used → usedToken', () async {
      stub(400, {'error': 'reset_used'});

      expect(
        await service.confirm(token: _token, newPassword: 'new-password-1'),
        PasswordResetConfirmOutcome.usedToken,
      );
    });

    test('400 reset_expired → expiredToken', () async {
      stub(400, {'error': 'reset_expired'});

      expect(
        await service.confirm(token: _token, newPassword: 'new-password-1'),
        PasswordResetConfirmOutcome.expiredToken,
      );
    });

    test('no response → network', () async {
      when(
        () => dio.post(
          Endpoints.passwordResetConfirm,
          data: any(named: 'data'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: _options(),
          type: DioExceptionType.connectionError,
        ),
      );

      expect(
        await service.confirm(token: _token, newPassword: 'new-password-1'),
        PasswordResetConfirmOutcome.network,
      );
    });

    test('fixed copy for every token state', () {
      expect(
        passwordResetConfirmMessage(PasswordResetConfirmOutcome.done),
        'Пароль изменён. Войдите с новым паролем',
      );
      expect(
        passwordResetConfirmMessage(PasswordResetConfirmOutcome.expiredToken),
        'Срок действия ссылки истёк. Запросите новую',
      );
    });
  });
}
