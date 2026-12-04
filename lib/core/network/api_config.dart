/// Immutable configuration for the approved FMS API origin and prefix.
///
/// Only HTTPS is supported here, including development. Loopback HTTP is not
/// needed by the current product. No implicit production endpoint.
final class ApiConfig {
  ApiConfig({
    required String baseUrl,
    this.connectTimeout = const Duration(seconds: 15),
    this.sendTimeout = const Duration(seconds: 30),
    this.receiveTimeout = const Duration(seconds: 30),
  }) : baseUri = _parseBase(baseUrl) {
    if (connectTimeout <= Duration.zero ||
        sendTimeout <= Duration.zero ||
        receiveTimeout <= Duration.zero) {
      throw ArgumentError('API timeouts must be positive.');
    }
  }

  final Uri baseUri;
  final Duration connectTimeout;
  final Duration sendTimeout;
  final Duration receiveTimeout;

  static Uri _parseBase(String raw) {
    // Validate raw text before URI normalization. FMS uses /api/, not /api/v1/.
    final match = RegExp(r'^https://[A-Za-z0-9.\-\[\]:]+/api/
      throw ArgumentError('Expected an explicit HTTPS API base ending /api/.');
    }
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path != '/api/' ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw ArgumentError('Invalid API base configuration.');
    }
    return uri;
  }

  /// Conservative ASCII path grammar. The one reviewed exception is %20
  /// within the final vehicle plate segment, never arbitrary percent escapes.
  Uri endpoint(String relativePath) {
    final plain = RegExp(r'^[A-Za-z0-9_~.\-]+(?:/[A-Za-z0-9_~.\-]+)*$')
        .firstMatch(relativePath);
    final plate = RegExp(r'^vehicles/by-plate/[A-Za-z0-9]+(?:(?:%20|-)[A-Za-z0-9]+)*$')
        .firstMatch(relativePath);
    final valid = (plain != null && plain.end == relativePath.length) ||
        (plate != null && plate.end == relativePath.length);
    if (!valid || relativePath.split('/').any((s) => s == '.' || s == '..')) {
      throw ArgumentError('Invalid relative API endpoint.');
    }
    return baseUri.resolve(relativePath);
  }

  bool matchesDestination(Uri actual, String relativePath) {
    final expected = endpoint(relativePath);
    return actual.scheme == expected.scheme &&
        actual.host == expected.host &&
        actual.port == expected.port &&
        actual.userInfo.isEmpty &&
        !actual.hasFragment &&
        actual.path == expected.path;
  }
}

/// RFC 6750 bearer syntax. Full-span match rejects trailing control characters
/// as well as embedded whitespace; no token is retained or normalized.
bool isValidBearerToken(String token) {
  final match = RegExp(r'^[A-Za-z0-9._~+/\-]+=*$').firstMatch(token);
  return match != null && match.end == token.length;
}
).firstMatch(raw);
    if (match == null || match.end != raw.length) {
      throw ArgumentError('Expected an explicit HTTPS API base ending /api/.');
    }
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path != '/api/' ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw ArgumentError('Invalid API base configuration.');
    }
    return uri;
  }

  /// Conservative ASCII path grammar. The one reviewed exception is %20
  /// within the final vehicle plate segment, never arbitrary percent escapes.
  Uri endpoint(String relativePath) {
    final plain = RegExp(r'^[A-Za-z0-9_~.\-]+(?:/[A-Za-z0-9_~.\-]+)*$')
        .firstMatch(relativePath);
    final plate = RegExp(r'^vehicles/by-plate/[A-Za-z0-9]+(?:(?:%20|-)[A-Za-z0-9]+)*$')
        .firstMatch(relativePath);
    final valid = (plain != null && plain.end == relativePath.length) ||
        (plate != null && plate.end == relativePath.length);
    if (!valid || relativePath.split('/').any((s) => s == '.' || s == '..')) {
      throw ArgumentError('Invalid relative API endpoint.');
    }
    return baseUri.resolve(relativePath);
  }

  bool matchesDestination(Uri actual, String relativePath) {
    final expected = endpoint(relativePath);
    return actual.scheme == expected.scheme &&
        actual.host == expected.host &&
        actual.port == expected.port &&
        actual.userInfo.isEmpty &&
        !actual.hasFragment &&
        actual.path == expected.path;
  }
}

/// RFC 6750 bearer syntax. Full-span match rejects trailing control characters
/// as well as embedded whitespace; no token is retained or normalized.
bool isValidBearerToken(String token) {
  final match = RegExp(r'^[A-Za-z0-9._~+/\-]+=*$').firstMatch(token);
  return match != null && match.end == token.length;
}
