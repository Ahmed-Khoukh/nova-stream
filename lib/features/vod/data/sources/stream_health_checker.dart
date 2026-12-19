import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import '../../../../core/network/api_client.dart';
import '../../domain/models/stream_source.dart';

/// Result of a probe on a potential video stream.
class StreamHealthResult {
  final bool isValid;
  final int latencyMs;
  final String? contentType;
  final int? statusCode;
  final String? error;
  final StreamSource? promotedSource;

  const StreamHealthResult({
    required this.isValid,
    required this.latencyMs,
    this.contentType,
    this.statusCode,
    this.error,
    this.promotedSource,
  });
}

/// Probes media stream URLs to verify playability, latency, and valid MIME types.
class StreamHealthChecker {
  final Dio _dio;

  StreamHealthChecker({Dio? customDio})
      : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                sendTimeout: const Duration(seconds: 4),
                headers: {
                  'User-Agent': ApiClient.defaultUserAgent,
                  'Accept': '*/*',
                },
                validateStatus: (status) => status != null && status < 500,
              ),
            );

  /// Performs a fast verification probe on a StreamSource.
  Future<StreamHealthResult> check(
    StreamSource source, {
    Duration timeout = const Duration(seconds: 4),
    CancelToken? cancelToken,
  }) async {
    final headers = <String, dynamic>{
      'User-Agent': ApiClient.defaultUserAgent,
      ...?source.headers,
    };

    final primaryResult = await _probeUrl(
      source.url,
      headers: headers,
      timeout: timeout,
      cancelToken: cancelToken,
    );

    if (primaryResult.isValid) {
      return primaryResult;
    }

    // Failover probe: If primary URL failed (e.g. 429 or 404), check available backup mirrors
    if (source.backupSources.isNotEmpty) {
      for (final backup in source.backupSources.take(3)) {
        if (cancelToken != null && cancelToken.isCancelled) break;
        final backupHeaders = <String, dynamic>{
          'User-Agent': ApiClient.defaultUserAgent,
          ...?backup.headers,
        };
        final backupResult = await _probeUrl(
          backup.url,
          headers: backupHeaders,
          timeout: const Duration(seconds: 2),
          cancelToken: cancelToken,
        );
        if (backupResult.isValid) {
          final remainingBackups = [
            source,
            ...source.backupSources.where((b) => b.url != backup.url),
          ];
          final promoted = backup.copyWith(backupSources: remainingBackups);
          return StreamHealthResult(
            isValid: true,
            latencyMs: backupResult.latencyMs,
            contentType: backupResult.contentType,
            statusCode: backupResult.statusCode,
            promotedSource: promoted,
          );
        }
      }
    }

    return primaryResult;
  }

  Future<StreamHealthResult> _probeUrl(
    String url, {
    required Map<String, dynamic> headers,
    required Duration timeout,
    CancelToken? cancelToken,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      Response response;
      Future<Response> fetchRange() {
        final rangeHeaders = Map<String, dynamic>.from(headers);
        rangeHeaders['Range'] = 'bytes=0-1024';
        return _dio.get(
          url,
          options: Options(headers: rangeHeaders, responseType: ResponseType.stream),
          cancelToken: cancelToken,
        ).timeout(timeout);
      }

      var wasRangeProbe = false;
      if (url.toLowerCase().contains('.m3u8')) {
        // HLS edge servers frequently drop or stall HEAD requests; probe directly with 1KB GET Range.
        wasRangeProbe = true;
        try {
          response = await fetchRange();
        } on DioException catch (e) {
          if (e.response != null) {
            response = e.response!;
          } else {
            rethrow;
          }
        }
      } else {
        // 1. Try lightweight HEAD request
        try {
          response = await _dio.head(
            url,
            options: Options(headers: headers),
            cancelToken: cancelToken,
          ).timeout(timeout);
        } on DioException catch (e) {
          if (e.response != null) {
            response = e.response!;
          } else {
            rethrow;
          }
        }

        // If HEAD is rejected with 400, 403, 405, or 429, retry with a tiny GET byte range
        final initialStatus = response.statusCode ?? 0;
        if (initialStatus == 400 ||
            initialStatus == 403 ||
            initialStatus == 405 ||
            initialStatus == 429) {
          try {
            response = await fetchRange();
            wasRangeProbe = true;
          } on DioException catch (e) {
            final errData = e.response?.data;
            if (errData is ResponseBody) {
              unawaited(errData.stream.listen(null).cancel());
            }
          } catch (_) {}
        }
      }

      final previewText = wasRangeProbe ? await _readPreviewSnippet(response.data) : '';
      stopwatch.stop();
      final statusCode = response.statusCode ?? 0;
      final contentType = response.headers.value('content-type')?.toLowerCase() ?? '';
      final lowerPreview = previewText.toLowerCase();

      final isGoodStatus = statusCode >= 200 && statusCode < 400;
      final isVideoContent = contentType.contains('video') ||
          contentType.contains('mpegurl') ||
          contentType.contains('octet-stream') ||
          url.contains('.m3u8') ||
          url.contains('.mp4');

      final isHtmlError = contentType.contains('text/html') ||
          lowerPreview.contains('<html') ||
          lowerPreview.contains('<!doctype');
      final isInvalidM3u8 = url.toLowerCase().contains('.m3u8') &&
          previewText.trim().isNotEmpty &&
          !previewText.contains('#EXTM3U');

      // Block known ad/upgrade clips or small videos (e.g. 824KB MovieBox update notice).
      // For 206 Partial Content Range fallback responses, Content-Length is only the slice (1025 bytes),
      // so inspect Content-Range's total size suffix instead.
      int? totalMediaBytes;
      if (statusCode == 206) {
        final contentRange = response.headers.value('content-range');
        final totalMatch = contentRange != null ? RegExp(r'/(\d+)$').firstMatch(contentRange.trim()) : null;
        if (totalMatch != null) {
          totalMediaBytes = int.tryParse(totalMatch.group(1)!);
        }
      } else {
        final contentLengthStr = response.headers.value('content-length');
        totalMediaBytes = contentLengthStr != null ? int.tryParse(contentLengthStr) : null;
      }
      final isTooSmallForMedia = totalMediaBytes != null &&
          totalMediaBytes > 0 &&
          totalMediaBytes < 20 * 1024 * 1024 &&
          url.contains('.mp4');

      final isKnownAdUrl = url.contains('/other/') ||
          url.contains('aoneroom.com/other/') ||
          url.contains('80da52722ee7de7a4303290af6783424');

      final isValid = isGoodStatus &&
          isVideoContent &&
          !isHtmlError &&
          !isInvalidM3u8 &&
          !isTooSmallForMedia &&
          !isKnownAdUrl;

      return StreamHealthResult(
        isValid: isValid,
        latencyMs: stopwatch.elapsedMilliseconds,
        contentType: contentType,
        statusCode: statusCode,
      );
    } catch (e) {
      stopwatch.stop();
      return StreamHealthResult(
        isValid: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        error: e.toString(),
      );
    }
  }

  Future<String> _readPreviewSnippet(dynamic data) async {
    if (data is String) {
      return data.length > 1024 ? data.substring(0, 1024) : data;
    }
    if (data is List<int>) {
      return utf8.decode(data.take(1024).toList(), allowMalformed: true);
    }
    if (data is! ResponseBody) return '';

    final bytes = <int>[];
    final completer = Completer<String>();
    StreamSubscription<List<int>>? sub;
    sub = data.stream.listen(
      (chunk) {
        final remaining = 1024 - bytes.length;
        if (remaining > 0) {
          bytes.addAll(chunk.length > remaining ? chunk.take(remaining) : chunk);
        }
        if (bytes.length >= 1024 && !completer.isCompleted) {
          unawaited(sub?.cancel());
          completer.complete(utf8.decode(bytes, allowMalformed: true));
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete(utf8.decode(bytes, allowMalformed: true));
        }
      },
      onError: (_) {
        if (!completer.isCompleted) {
          completer.complete(utf8.decode(bytes, allowMalformed: true));
        }
      },
      cancelOnError: true,
    );
    return completer.future.timeout(
      const Duration(milliseconds: 500),
      onTimeout: () {
        unawaited(sub?.cancel());
        return utf8.decode(bytes, allowMalformed: true);
      },
    );
  }
}
