import 'package:dio/dio.dart';

import '../domain/failure/failure.dart';
import '../domain/result/result.dart';
import 'api_client.dart';
import 'api_config.dart';

/// Permanent cancellation owned by one read workspace, not proof that a
/// remote request was not received. No raw Dio handle escapes.
final class ScopedReadCancellation {
  final _token = CancelToken();
  bool get cancelled => _token.isCancelled;
  void cancel() {
    if (!cancelled) _token.cancel();
  }
}

/// Read-only boundary for a trusted, session-bound token supplier.
/// Not an authorization grant or a durable publication lock.
final class ScopedReadClient {
  ScopedReadClient({
    required ApiClient client,
    required String origin,
    required String? Function() token,
    required bool Function() isScopeCurrent,
    ScopedReadCancellation? cancellation,
  }) : _client = client, _token = token, _current = isScopeCurrent,
       _cancellation = cancellation {
    if (client.origin != origin) {
      throw ArgumentError('Read scope and API origin mismatch.');
    }
  }

  final ApiClient _client;
  final String? Function() _token;
  final bool Function() _current;
  final ScopedReadCancellation? _cancellation;

  bool get _admitted => _cancellation?.cancelled != true && _current();

  Future<Result<T>> get<T>(
    String path, T Function(Object?) decode, {Map<String, Object>? query}
  ) async {
    if (!_admitted) return const Result.error(AuthorizationFailure());
    final token = _token();
    if (!_admitted) return const Result.error(AuthorizationFailure());
    if (token == null || token.isEmpty) {
      return const Result.error(AuthenticationFailure());
    }
    if (!isValidBearerToken(token)) {
      return const Result.error(SecurityFailure());
    }
    final result = await _client.request<T>(
      method: ApiMethod.get, path: path, query: query,
      bearerToken: token, decode: decode,
      cancelToken: _cancellation?._token,
    );
    if (_cancellation?.cancelled == true) return const Result.error(CancelledFailure());
    if (!_admitted) return const Result.error(AuthorizationFailure());
    return result;
  }
}

bool isSafeRecordSegment(String value) {
  final match = RegExp(r'^[A-Za-z0-9_~.\-]+$').firstMatch(value);
  return match != null && match.end == value.length &&
      value != '.' && value != '..';
}
