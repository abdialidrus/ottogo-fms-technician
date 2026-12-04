import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'api_config.dart';
import 'error_response_transformer.dart';

/// A safe marker for a blocked request. No rejected URL or header is retained.
final class ApiSecurityViolation implements Exception {
  const ApiSecurityViolation();
}

/// Immutable per-request contract, shared only with the transport boundary.
final class ApiRequestPolicy {
  ApiRequestPolicy({
    required this.path,
    required this.method,
    required Set<int> successStatuses,
  }) : successStatuses = Set<int>.unmodifiable(successStatuses) {
    if (this.successStatuses.isEmpty ||
        this.successStatuses.any((s) => s < 200 || s >= 300)) {
      throw ArgumentError('Expected explicit 2xx success status codes.');
    }
    validateStatus = (status) =>
        status != null && this.successStatuses.contains(status);
  }

  static const extraKey = 'fms.request_policy';
  final String path;
  final String method;
  final Set<int> successStatuses;
  late final ValidateStatus validateStatus;
}

/// Infrastructure only. The composition root must not expose raw Dio to
/// feature consumers. The injected adapter is trusted (normally test-only).
abstract final class DioFactory {
  static Dio create(ApiConfig config, {HttpClientAdapter? adapter}) {
    final dio = Dio(
      BaseOptions(
        baseUrl: config.baseUri.toString(),
        connectTimeout: config.connectTimeout,
        sendTimeout: config.sendTimeout,
        receiveTimeout: config.receiveTimeout,
        responseType: ResponseType.json,
        contentType: Headers.jsonContentType,
        headers: <String, Object>{'Accept': Headers.jsonContentType},
        followRedirects: false,
        maxRedirects: 0,
        receiveDataWhenStatusError: true,
        validateStatus: (status) => status == 200,
      ),
    );
    dio.transformer = ErrorResponseTransformer();
    dio.httpClientAdapter = _GuardedAdapter(
      config,
      adapter ?? dio.httpClientAdapter,
    );
    return dio;
  }
}

/// Last boundary before the trusted native adapter. Checks the effective
/// destination even if a future interceptor changes RequestOptions.
final class _GuardedAdapter implements HttpClientAdapter {
  _GuardedAdapter(this._config, this._delegate);

  final ApiConfig _config;
  final HttpClientAdapter _delegate;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final policy = options.extra[ApiRequestPolicy.extraKey];
    var safe = false;
    if (policy is ApiRequestPolicy) {
      try {
        safe = options.path == policy.path &&
            options.method == policy.method &&
            _config.matchesDestination(options.uri, policy.path) &&
            !options.followRedirects &&
            options.maxRedirects == 0 &&
            identical(options.validateStatus, policy.validateStatus) &&
            options.responseType == ResponseType.json &&
            options.receiveDataWhenStatusError &&
            !options.headers.keys.any((key) => key.toLowerCase() == 'host');
      } on ArgumentError {
        safe = false;
      } on FormatException {
        safe = false;
      }
    }
    if (!safe) {
      throw DioException(
        requestOptions: options,
        error: const ApiSecurityViolation(),
      );
    }
    return _delegate.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => _delegate.close(force: force);
}
