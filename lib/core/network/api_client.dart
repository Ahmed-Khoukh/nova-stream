import 'package:dio/dio.dart';
import 'network_exceptions.dart';
import 'retry_interceptor.dart';

/// ApiClient provides configured, resilient HTTP requests across NovaStream.
class ApiClient {
  late final Dio dio;

  static const String defaultUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36';

  ApiClient({Dio? customDio}) {
    dio = customDio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 12),
            sendTimeout: const Duration(seconds: 10),
            headers: {
              'User-Agent': defaultUserAgent,
              'Accept': '*/*',
            },
            validateStatus: (status) => status != null && status >= 200 && status < 400,
          ),
        );

    // Attach retry interceptor for network resilience
    dio.interceptors.add(RetryInterceptor(dio: dio));
  }

  /// Performs a GET request and handles exceptions.
  Future<dynamic> get(
    String url, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await dio.get(
        url,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      );
      return response.data;
    } on DioException catch (e) {
      throw NetworkException.fromDioException(e);
    } catch (e) {
      throw UnknownNetworkException(e.toString());
    }
  }

  /// Fetches raw text content (specifically for downloading large M3U playlist files).
  Future<String> fetchRawText(
    String url, {
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) async {
    try {
      final response = await dio.get<String>(
        url,
        cancelToken: cancelToken,
        onReceiveProgress: onReceiveProgress,
        options: Options(
          responseType: ResponseType.plain,
        ),
      );
      return response.data ?? '';
    } on DioException catch (e) {
      throw NetworkException.fromDioException(e);
    } catch (e) {
      throw UnknownNetworkException(e.toString());
    }
  }
}
