enum ApiFailureKind {
  /// No response: offline, server down, or a timeout.
  network,

  /// The token is missing or no longer valid.
  unauthorized,

  /// The ride doesn't exist on the server (or belongs to someone else).
  notFound,

  /// The server refused the data (HTTP 400 and similar).
  rejected,

  /// The server failed (HTTP 5xx), or a tunnel in front of it did.
  server,
}

class ApiException implements Exception {
  const ApiException(this.kind, this.message);

  final ApiFailureKind kind;
  final String message;

  @override
  String toString() => 'ApiException(${kind.name}): $message';
}
