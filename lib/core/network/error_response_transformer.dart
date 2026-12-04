import 'package:dio/dio.dart';

/// Error bodies are optional evidence. A malformed error body must not hide
/// the HTTP status; a malformed successful JSON body must remain a failure.
final class ErrorResponseTransformer extends SyncTransformer {
  @override
  Future<dynamic> transformResponse(
    RequestOptions options,
    ResponseBody responseBody,
  ) async {
    try {
      return await super.transformResponse(options, responseBody);
    } on FormatException {
      if (!options.validateStatus(responseBody.statusCode)) {
        return null;
      }
      rethrow;
    }
  }
}
