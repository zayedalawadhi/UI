/// Normalized base exception for all AI provider errors across AI Core.
abstract class AiException implements Exception {
  const AiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Thrown when no API key has been configured for the requested provider.
class AiApiKeyMissingException extends AiException {
  const AiApiKeyMissingException(String providerName)
    : super(
        '$providerName API key is not configured. Please open Settings and add your API key.',
      );
}

/// Thrown when authentication or permissions fail (HTTP 401 or 403).
class AiAuthException extends AiException {
  const AiAuthException(super.message, {super.statusCode});
}

/// Thrown when rate limits or quotas/credits are exceeded (HTTP 429).
class AiRateLimitException extends AiException {
  const AiRateLimitException(
    super.message, {
    super.statusCode = 429,
    this.isQuotaExceeded = false,
  });

  /// True if the error specifically indicates exhausted quota/billing rather than short-term rate limits.
  final bool isQuotaExceeded;
}

/// Thrown when an invalid argument or malformed request payload is sent (HTTP 400).
class AiBadRequestException extends AiException {
  const AiBadRequestException(super.message, {super.statusCode = 400});
}

/// Thrown when the requested model is not found or unsupported (HTTP 404).
class AiNotFoundException extends AiException {
  const AiNotFoundException(super.message, {super.statusCode = 404});
}

/// Thrown when provider servers encounter an internal or temporary error (HTTP 500/502/503/504).
class AiServerException extends AiException {
  const AiServerException(super.message, {super.statusCode});
}

/// Thrown when a network timeout, DNS failure, TLS handshake, or connection drop occurs.
class AiNetworkException extends AiException {
  const AiNetworkException(super.message);
}

/// Thrown when the model prompt or completion is blocked by safety filters.
class AiContentBlockedException extends AiException {
  const AiContentBlockedException([
    super.message = 'The content was blocked by provider safety policies.',
  ]);
}

/// Thrown when the model returns an empty or unusable response without text.
class AiEmptyResponseException extends AiException {
  const AiEmptyResponseException([
    super.message = 'The AI model returned an empty response with no text.',
  ]);
}
