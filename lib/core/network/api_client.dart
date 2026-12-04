import 'package:dio/dio.dart';

import '../data/mappers/dio_failure_mapper.dart';
import '../domain/failure/failure.dart';
import '../domain/result/result.dart';
import 'api_config.dart';
import 'dio_factory.dart';

enum ApiMethod {
  get('GET'),
  post('POST'),
  put('PUT');

  const ApiMethod(this.value);
  final String value;
}

/// Typed JSON API boundary. No public raw Dio, URL/header/status overrides,
/// global bearer token, logging or retry. Owned by the composition root.
final class ApiClient {
  ApiClient({
    required ApiConfig config,
    HttpClientAdapter? adapter,
    DateTime Function()? clock,
  }) : _config = config,
       _dio = DioFactory.create(config, adapter: adapter),
       _mapper = DioFailureMapper(clock: clock);

  final ApiConfig _config;
  final Dio _dio;
  final DioFailureMapper _mapper;
  bool _closed = false;

  /// Canonical origin, used for explicit scope binding by read adapters.
  String get origin => _config.baseUri.origin;

  /// The decoder validates an endpoint-specific response envelope. Expected
  /// contract mismatches use FormatException; programming errors propagate.
  /// Token, data and query values must come from the authorized feature.
  /// No raw secret should ever be supplied in the query or path.
  Future<Result<T>> request<T>({
    required ApiMethod method,
    required String path,
    required T Function(Object? body) decode,
    Set<int> successStatuses = const <int>{200},
    Map<String, Object>? query,
    Object? data,
    String? bearerToken,
    Set<String> allowedValidationFields = const <String>{},
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) async {
    if (_closed) {
      return const Result.error(InvalidOperationFailure());
    }
    try {
      _config.endpoint(path);
    } on ArgumentError {
      return const Result.error(SecurityFailure());
    }
    if (bearerToken != null &&
        !isValidBearerToken(bearerToken)) {
      return const Result.error(SecurityFailure());
    }
    if (method == ApiMethod.get && data != null) {
      return const Result.error(InvalidOperationFailure());
    }
    final ApiRequestPolicy policy;
    try {
      policy = ApiRequestPolicy(
        path: path,
        method: method.value,
        successStatuses: successStatuses,
      );
    } on ArgumentError {
      return const Result.error(InvalidOperationFailure());
    }
    final fields = Set<String>.unmodifiable(allowedValidationFields);
    // FMS-specific error semantics only for the three reviewed auth routes.
    final authentication = switch ((method, path)) {
      (ApiMethod.post, 'auth/login-mobile') ||
      (ApiMethod.get, 'auth/me') ||
      (ApiMethod.post, 'auth/logout') => true,
      _ => false,
    };
    final Response<Object?> response;
    try {
      response = await _dio.request<Object?>(
        path,
        data: data,
        queryParameters: query == null ? null : Map<String, Object>.of(query),
        cancelToken: cancelToken,
        onSendProgress: onSendProgress,
        onReceiveProgress: onReceiveProgress,
        options: Options(
          method: method.value,
          contentType: data is FormData
              ? Headers.multipartFormDataContentType
              : Headers.jsonContentType,
          headers: <String, Object>{
            if (bearerToken != null) 'Authorization': 'Bearer $bearerToken',
          },
          extra: <String, Object>{ApiRequestPolicy.extraKey: policy},
          validateStatus: policy.validateStatus,
        ),
      );
    } on DioException catch (exception) {
      return Result.error(
        _mapper.map(exception, allowedValidationFields: fields,
          authentication: authentication),
      );
    } on FormatException {
      return const Result.error(InvalidResponseFailure());
    }
    if (_closed || cancelToken?.isCancelled == true) {
      return const Result.error(CancelledFailure());
    }
    if (!policy.validateStatus(response.statusCode)) {
      return const Result.error(InvalidResponseFailure());
    }
    // Dio's JSON transformer can return plain text for non-JSON MIME types.
    // Every currently approved FMS success example has a JSON body.
    final types = response.headers['content-type'];
    if (types == null ||
        types.length != 1 ||
        !_isJsonContentType(types.single)) {
      return const Result.error(InvalidResponseFailure());
    }
    try {
      return Result.ok(decode(response.data));
    } on FormatException {
      return const Result.error(InvalidResponseFailure());
    }
  }

  bool _isJsonContentType(String raw) {
    final mime = raw.split(';').first.trim().toLowerCase();
    return mime == 'application/json' ||
        (mime.startsWith('application/') && mime.endsWith('+json'));
  }

  /// Idempotent, owner-controlled resource disposal. Pending work is not
  /// proof of non-application if transport was interrupted.
  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    _dio.close(force: true);
  }
}
