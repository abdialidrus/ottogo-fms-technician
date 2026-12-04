import 'package:dio/dio.dart';
import '../domain/auth.dart';
import 'auth_contract.dart';

/// Only an explicit HTTPS origin is accepted. No log interceptor, redirect,
/// automatic retry or global bearer header. Credentials never enter URLs.
Dio createAuthClient(String origin) {
  final uri = Uri.tryParse(origin);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
      uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    throw ArgumentError('FMS_API_ORIGIN must be an HTTPS origin.');
  }
  return Dio(BaseOptions(baseUrl: uri.origin,
    connectTimeout: const Duration(seconds: 15),
    sendTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 30),
    followRedirects: false, maxRedirects: 0,
    headers: {'Accept': 'application/json'},
    contentType: Headers.jsonContentType,
    validateStatus: (status) => status == 200));
}

class DioAuthGateway implements AuthGateway {
  DioAuthGateway(this._dio);
  final Dio _dio;

  Options _bearer(String token) => Options(headers: {'Authorization': 'Bearer $token'});

  Future<T> _call<T>(Future<Response<dynamic>> Function() request,
      T Function(Object?) parse, {bool login = false}) async {
    try {
      final response = await request();
      return parse(response.data);
    } on DioException catch (e) {
      throw mapAuthFailure(e, login: login);
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure(AuthFailureKind.invalidResponse);
    }
  }

  @override
  Future<LoginGrant> login(String email, String password) => _call(
    () => _dio.post('/api/auth/login-mobile', data: {'email': email, 'password': password}),
    parseLogin, login: true);

  @override
  Future<AccountProfile> profile(String token) => _call(
    () => _dio.get('/api/auth/me', options: _bearer(token)), parseProfile);

  @override
  Future<void> logout(String token) => _call(
    () => _dio.post('/api/auth/logout', options: _bearer(token)), parseLogout);
}

AuthFailure mapAuthFailure(DioException e, {required bool login}) {
  final response = e.response;
  final status = response?.statusCode;
  final body = response?.data;
  if (status == 429) {
    final header = int.tryParse(response?.headers.value('retry-after') ?? '');
    final raw = body is Map ? body['retryAfterSeconds'] : null;
    final seconds = [if (header != null && header >= 0) header,
      if (raw is int && raw >= 0) raw].fold<int>(10, (a, b) => a > b ? a : b);
    return AuthFailure(AuthFailureKind.rateLimited, retryAfterSeconds: seconds);
  }
  if (status == 401) return AuthFailure(login ? AuthFailureKind.invalidCredentials : AuthFailureKind.unauthorized);
  if (status == 403) return AuthFailure(body is Map && body['error'] == 'account_inactive'
    ? AuthFailureKind.inactive : AuthFailureKind.forbidden);
  if (status != null && status >= 500) return const AuthFailure(AuthFailureKind.server);
  if (e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.sendTimeout ||
      e.type == DioExceptionType.receiveTimeout || e.type == DioExceptionType.connectionError) {
    return const AuthFailure(AuthFailureKind.network);
  }
  // Never expose raw server messages, response bodies, request options or stack traces.
  return const AuthFailure(AuthFailureKind.unexpected);
}
