import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ottogo_fms_technician/core/domain/failure/failure.dart';
import 'package:ottogo_fms_technician/core/domain/result/result.dart';
import 'package:ottogo_fms_technician/core/network/api_client.dart';
import 'package:ottogo_fms_technician/core/network/api_config.dart';
import 'package:ottogo_fms_technician/core/network/dio_factory.dart';

final class _FakeAdapter implements HttpClientAdapter {
  int calls = 0;
  int closes = 0;
  int status = 200;
  String body = '{"data":7}';
  String contentType = 'application/json';
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    last = options;
    // Consume the outgoing body when provided, without making a network call.
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    return ResponseBody.fromString(
      body,
      status,
      headers: {Headers.contentTypeHeader: [contentType]},
    );
  }

  @override
  void close({bool force = false}) {
    closes++;
  }
}

int _decode(Object? body) {
  if (body is Map<String, dynamic> && body['data'] is int) {
    return body['data'] as int;
  }
  throw const FormatException('Invalid synthetic envelope.');
}

void main() {
  late _FakeAdapter adapter;
  late ApiConfig config;
  late ApiClient client;
  setUp(() {
    adapter = _FakeAdapter();
    config = ApiConfig(baseUrl: 'https://example.invalid/api/');
    client = ApiClient(config: config, adapter: adapter);
    addTearDown(client.close);
  });

  test('GET preserves prefix, query, scoped bearer and exact status', () async {
    final result = await client.request(
      method: ApiMethod.get,
      path: 'vehicles',
      query: {'page': 2},
      bearerToken: 'synthetic-token',
      decode: _decode,
    );
    expect((result as Ok<int>).value, 7);
    expect(adapter.last!.uri.path, '/api/vehicles');
    expect(adapter.last!.uri.queryParameters, {'page': '2'});
    expect(adapter.last!.headers['Authorization'], 'Bearer synthetic-token');
    expect(adapter.last!.followRedirects, isFalse);
    expect(adapter.calls, 1);
  });

  test('HTTP 201 must be explicitly selected for POST points', () async {
    adapter.status = 201;
    final bad = await client.request(
      method: ApiMethod.get, path: 'vehicles', decode: _decode,
    );
    expect((bad as Err<int>).failure, const InvalidResponseFailure());
    final good = await client.request(
      method: ApiMethod.post, path: 'fuel-calibrations/c/points',
      successStatuses: {201}, data: {'points': <Object>[]}, decode: _decode,
    );
    expect((good as Ok<int>).value, 7);
    expect(adapter.last!.method, 'POST');
    expect(adapter.calls, 2);
  });

  test('invalid input never reaches transport', () async {
    for (final path in ['../auth/me', '/api/auth/me', 'https://evil.invalid/x', 'vehicles/%2e%2e']) {
      final result = await client.request(
        method: ApiMethod.get, path: path, bearerToken: 'synthetic-token', decode: _decode,
      );
      expect((result as Err<int>).failure, const SecurityFailure());
    }
    final badToken = await client.request(
      method: ApiMethod.get, path: 'auth/me', bearerToken: 'bad\r\nheader', decode: _decode,
    );
    expect((badToken as Err<int>).failure, const SecurityFailure());
    expect(adapter.calls, 0);
  });

  test('malformed HTTP error body retains status, success does not', () async {
    adapter.body = '{"broken":';
    for (final entry in <int, Failure>{
      401: const AuthenticationFailure(),
      422: ValidationFailure({}),
      503: ServerFailure(503),
      200: const InvalidResponseFailure(),
    }.entries) {
      adapter.status = entry.key;
      final result = await client.request(method: ApiMethod.get, path: 'vehicles', decode: _decode);
      expect((result as Err<int>).failure, entry.value);
    }
    expect(adapter.calls, 4);
  });

  test('non-JSON success and redirect are not accepted or replayed', () async {
    adapter.contentType = 'text/plain';
    var result = await client.request(method: ApiMethod.get, path: 'vehicles', decode: _decode);
    expect((result as Err<int>).failure, const InvalidResponseFailure());
    adapter.status = 302;
    result = await client.request(method: ApiMethod.get, path: 'vehicles', decode: _decode);
    expect((result as Err<int>).failure, const InvalidResponseFailure());
    expect(adapter.calls, 2);
  });

  test('decoder contract failure is mapped but programming errors propagate', () async {
    adapter.body = '{"data":"wrong"}';
    final result = await client.request(method: ApiMethod.get, path: 'vehicles', decode: _decode);
    expect((result as Err<int>).failure, const InvalidResponseFailure());
    adapter.body = '{"data":7}';
    await expectLater(client.request<int>(method: ApiMethod.get, path: 'vehicles',
        decode: (_) => throw StateError('synthetic')), throwsStateError);
  });

  test('pre-cancelled and closed client do not dispatch', () async {
    final token = CancelToken()..cancel();
    final cancelled = await client.request(method: ApiMethod.get, path: 'vehicles',
        decode: _decode, cancelToken: token);
    expect((cancelled as Err<int>).failure, const CancelledFailure());
    client.close();
    client.close();
    final closed = await client.request(method: ApiMethod.get, path: 'vehicles', decode: _decode);
    expect((closed as Err<int>).failure, const InvalidOperationFailure());
    expect(adapter.calls, 0);
    expect(adapter.closes, 1);
  });

  test('last transport boundary rejects changed origin, Host and status', () async {
    for (final mutate in <void Function(RequestOptions)>[
      (options) => options.baseUrl = 'https://evil.invalid/api/',
      (options) => options.headers['HOST'] = 'evil.invalid',
      (options) => options.validateStatus = (_) => true,
      (options) => options.followRedirects = true,
      (options) => options.path = 'vehicles/other',
    ]) {
      final dio = DioFactory.create(config, adapter: adapter);
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        mutate(options);
        handler.next(options);
      }));
      final policy = ApiRequestPolicy(path: 'vehicles', method: 'GET', successStatuses: {200});
      await expectLater(
        dio.get<Object?>('vehicles', options: Options(
          extra: {ApiRequestPolicy.extraKey: policy},
          validateStatus: policy.validateStatus,
        )),
        throwsA(isA<DioException>().having((e) => e.error, 'safe marker', isA<ApiSecurityViolation>())),
      );
    }
    expect(adapter.calls, 0);
  });
}
