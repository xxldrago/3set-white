import "package:dio/dio.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../api/api_error_map.dart" show mapApiError;
import "../api/endpoints.dart";
import "../auth/auth_notifier.dart" show dioClientProvider;

/// Stable, machine-only failure code from the `/config` boundary (D-19).
///
/// The raw HTTP/provider message is deliberately discarded: it can echo a
/// config fragment, an outbound secret or a token. Only the fixed [code]
/// crosses into the connection FSM.
class ConfigRepositoryException implements Exception {
  /// Creates an exception carrying one stable [code] and optional bounded
  /// retry interval (seconds). Never carries provider text.
  const ConfigRepositoryException(this.code, {this.retryAfterSec = 0});

  /// One of `auth_failed`, `no_active_key`, `config_invalid`, `unreachable`.
  final String code;

  /// Bounded retry seconds consumed from the body as a plain number (23.1).
  final int retryAfterSec;

  @override
  String toString() => "ConfigRepositoryException: $code";
}

/// Fetches the complete backend-built config through the shared Dio client.
///
/// D-01/D-04: the client sends only `serverId`; it never assembles a config,
/// never calls ARTEMIDA and never opens a second HTTP client. The returned map
/// is opaque — it is handed straight to the native bridge and is never logged,
/// rendered or included in an exception message.
class ConfigRepository {
  /// Creates a repository over the app's configured Dio (JWT + refresh).
  ConfigRepository(this._dio);

  final Dio _dio;

  /// GET `/api/mobile/config?serverId=id` and return the opaque config map.
  Future<Map<String, dynamic>> fetch(String serverId) async {
    try {
      final response = await _dio.get<dynamic>(
        Endpoints.config,
        queryParameters: <String, Object?>{"serverId": serverId},
      );
      final data = response.data;
      if (data is Map<Object?, Object?>) {
        if (data["ok"] == true && data["config"] is Map<Object?, Object?>) {
          // Keep the config opaque: no inspection, no logging, no copy of any
          // nested secret beyond the shallow type-safe map the bridge needs.
          return Map<String, dynamic>.from(
            data["config"] as Map<Object?, Object?>,
          );
        }
        // Body error is checked BEFORE HTTP status: the config route answers
        // 200 with {ok:false,error,retryAfterSec} on provider failure (23.1).
        final error = data["error"];
        if (error is String && error.isNotEmpty) {
          // The BFF's own stable codes keep their existing wire values.
          if (error == "no_active_key") {
            throw const ConfigRepositoryException("no_active_key");
          }
          if (error == "server_not_found") {
            throw const ConfigRepositoryException("config_invalid");
          }
          // The ARTEMIDA wire family is mapped by the single pure mapper; a
          // numeric retry interval is consumed, never a header string or text.
          final mapped = mapApiError(error, data["retryAfterSec"]);
          throw ConfigRepositoryException(
            mapped.code.wire,
            retryAfterSec: mapped.retryAfterSec,
          );
        }
      }
      throw const ConfigRepositoryException("config_invalid");
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401) throw const ConfigRepositoryException("auth_failed");
      if (status == 403) throw const ConfigRepositoryException("no_active_key");
      throw const ConfigRepositoryException("unreachable");
    } on ConfigRepositoryException {
      rethrow;
    } on Object {
      // Any unexpected local failure is a generic reachability failure; never
      // propagate the raw exception text (D-19).
      throw const ConfigRepositoryException("unreachable");
    }
  }
}

/// Injectable `/config` repository provider, reusing the shared Dio (D-01).
final Provider<ConfigRepository> configRepositoryProvider =
    Provider<ConfigRepository>(
  (ref) => ConfigRepository(ref.read(dioClientProvider).dio),
);
