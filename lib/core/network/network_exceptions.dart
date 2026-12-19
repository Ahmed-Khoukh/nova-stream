import 'package:dio/dio.dart';

/// Base class for all network failures in NovaStream.
sealed class NetworkException implements Exception {
  final String message;
  const NetworkException(this.message);

  @override
  String toString() => message;

  factory NetworkException.fromDioException(DioException dioException) {
    switch (dioException.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const TimeoutNetworkException('Connection timed out. Check your internet connection.');
      case DioExceptionType.badResponse:
        final statusCode = dioException.response?.statusCode;
        if (statusCode == 401 || statusCode == 403) {
          return const UnauthorizedNetworkException('Invalid IPTV credentials or expired account.');
        } else if (statusCode != null && statusCode >= 500) {
          return ServerNetworkException('IPTV server error ($statusCode). Please try again later.');
        }
        return BadResponseNetworkException('Server returned error status code: $statusCode');
      case DioExceptionType.connectionError:
        return const ConnectionNetworkException('Could not connect to the IPTV server. Verify the Server URL.');
      case DioExceptionType.cancel:
        return const CancelledNetworkException('Request was cancelled.');
      default:
        return UnknownNetworkException(dioException.message ?? 'An unexpected network error occurred.');
    }
  }
}

class TimeoutNetworkException extends NetworkException {
  const TimeoutNetworkException(super.message);
}

class UnauthorizedNetworkException extends NetworkException {
  const UnauthorizedNetworkException(super.message);
}

class ServerNetworkException extends NetworkException {
  const ServerNetworkException(super.message);
}

class BadResponseNetworkException extends NetworkException {
  const BadResponseNetworkException(super.message);
}

class ConnectionNetworkException extends NetworkException {
  const ConnectionNetworkException(super.message);
}

class CancelledNetworkException extends NetworkException {
  const CancelledNetworkException(super.message);
}

class UnknownNetworkException extends NetworkException {
  const UnknownNetworkException(super.message);
}
