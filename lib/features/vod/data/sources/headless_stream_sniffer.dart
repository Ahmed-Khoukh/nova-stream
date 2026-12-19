import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import '../../domain/models/stream_source.dart';
import '../../ui/cinema_player_screen.dart';
import 'stream_health_checker.dart';
import 'stream_provider_config.dart';

/// Off-screen Android WebView sniffer that captures direct .m3u8/.mp4 media URLs
/// from embed hosts (VidLink, MultiEmbed) so movies and series play in libmpv.
class HeadlessStreamSniffer {
  static const MethodChannel _nativeChannel = MethodChannel('com.ahmedkhoukh.novastream/stream_sniffer');
  static const List<String> _nativeIgnoredExtensions = [
    '.ts',
    '.m4s',
    '.ico',
    '.mp3',
  ];
  static const List<String> _nativeStreamHints = [
    'm3u8',
    'mp4',
    '.mkv',
    '/master',
    '/playlist',
    '/manifest',
    '/hls/',
    '/proxy',
  ];

  final StreamHealthChecker _healthChecker;
  int _activeNativeSniffId = 0;
  CancelToken? _activeNativeCancelToken;

  HeadlessStreamSniffer({StreamHealthChecker? healthChecker})
      : _healthChecker = healthChecker ?? StreamHealthChecker();
  static const List<String> _blockedSniffHosts = [
    'doubleclick',
    'googlesyndication',
    'google-analytics',
    'adsco.re',
    'popads',
    'vastlyra',
    'clarity.ms',
    'histats',
    'adtrafficquality',
  ];

  static const List<String> _nonVideoExtensions = [
    '.srt',
    '.vtt',
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
    '.svg',
    '.js',
    '.css',
    '.woff',
    '.woff2',
  ];

  static const String _snifferJs = r'''
    (function() {
      if (window.__novaSnifferInstalled) return;
      window.__novaSnifferInstalled = true;

      function emit(u) {
        if (!u || typeof u !== 'string') return;
        try {
          var abs = new URL(u, window.location.href).href;
          if (abs.indexOf('.m3u8') !== -1 || abs.indexOf('.mp4') !== -1 || abs.indexOf('.mkv') !== -1) {
            NovaSniffer.postMessage(abs);
          }
        } catch(e) {}
      }

      if (window.fetch) {
        var origFetch = window.fetch;
        window.fetch = function(input, init) {
          try {
            var u = typeof input === 'string' ? input : (input && input.url);
            emit(u);
          } catch(e) {}
          return origFetch.apply(this, arguments);
        };
      }

      if (window.XMLHttpRequest) {
        var origOpen = XMLHttpRequest.prototype.open;
        XMLHttpRequest.prototype.open = function(method, url) {
          emit(url);
          return origOpen.apply(this, arguments);
        };
      }

      function scanDom() {
        var nodes = document.querySelectorAll('video, source');
        for (var i = 0; i < nodes.length; i++) {
          emit(nodes[i].currentSrc || nodes[i].src);
        }
        if (window.performance && performance.getEntriesByType) {
          var entries = performance.getEntriesByType('resource');
          for (var j = 0; j < entries.length; j++) {
            emit(entries[j].name);
          }
        }
        var welcomeForm = document.getElementById('welcome-play-form');
        if (welcomeForm) {
          var btn = document.querySelector('.play-button') || document.getElementById('play') || document.querySelector('.form-button-click');
          if (btn) { try { btn.click(); } catch(e) {} }
        }
      }

      scanDom();
      setTimeout(scanDom, 900);
      setTimeout(scanDom, 2200);
    })();
  ''';

  static const Map<String, String> _canonicalCapturedHeaders = {
    'user-agent': 'User-Agent',
    'referer': 'Referer',
    'origin': 'Origin',
    'cookie': 'Cookie',
    'authorization': 'Authorization',
  };

  /// Retains only safe playback headers from WebView captures with canonical header casing,
  /// stripping Chromium-only headers like `Accept-Encoding`, `Sec-Fetch-*`, `Host`, and `Connection`.
  @visibleForTesting
  static Map<String, String> sanitizePlaybackHeaders(
    Map<String, String> baseHeaders,
    dynamic rawCapturedHeaders,
  ) {
    final cleaned = <String, String>{};
    void putNormalized(String rawKey, String rawVal) {
      final canonicalKey = _canonicalCapturedHeaders[rawKey.trim().toLowerCase()];
      final val = rawVal.trim();
      if (canonicalKey != null && val.isNotEmpty) {
        cleaned[canonicalKey] = val;
      }
    }

    for (final entry in baseHeaders.entries) {
      putNormalized(entry.key, entry.value);
    }
    if (rawCapturedHeaders is Map) {
      for (final entry in rawCapturedHeaders.entries) {
        putNormalized(entry.key?.toString() ?? '', entry.value?.toString() ?? '');
      }
    }
    return cleaned;
  }

  /// Verifies that a captured stream URL is playable (rejects HTTP 429/403/404 or HTML error pages).
  @visibleForTesting
  Future<bool> verifyCandidateUrl(
    String url, {
    Map<String, String>? headers,
    CancelToken? cancelToken,
  }) async {
    final result = await _healthChecker.check(
      StreamSource(url: url, serverName: 'SnifferProbe', headers: headers),
      timeout: const Duration(milliseconds: 3000),
      cancelToken: cancelToken,
    );
    return result.isValid;
  }

  /// Validates native `shouldInterceptRequest` candidates, including extensionless HLS proxy URLs.
  @visibleForTesting
  static bool isNativeSniffCandidate(String rawUrl) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return false;
    }

    final lowerUrl = trimmed.toLowerCase();
    if (_blockedSniffHosts.any(lowerUrl.contains)) {
      return false;
    }

    final path = uri.path.toLowerCase();
    if (_nonVideoExtensions.any(path.endsWith) ||
        _nativeIgnoredExtensions.any(path.endsWith)) {
      return false;
    }

    if (isSniffableMediaUrl(trimmed)) return true;
    return _nativeStreamHints.any(lowerUrl.contains);
  }

  /// Validates whether [rawUrl] is a direct playable video/playlist URL rather than ads or static assets.
  static bool isSniffableMediaUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return false;
    }

    final lowerUrl = trimmed.toLowerCase();
    if (_blockedSniffHosts.any(lowerUrl.contains)) {
      return false;
    }

    final path = uri.path.toLowerCase();
    if (_nonVideoExtensions.any(path.endsWith)) {
      return false;
    }

    return path.endsWith('.m3u8') ||
        path.endsWith('.mp4') ||
        path.endsWith('.mkv') ||
        path.contains('/master.m3u8') ||
        path.contains('/playlist.m3u8');
  }

  /// Loads top embed providers invisibly on Android/iOS to extract a direct stream for libmpv.
  Future<StreamSource?> sniff({
    required int tmdbId,
    required bool isTv,
    int? season,
    int? episode,
    Duration perProviderTimeout = const Duration(seconds: 4),
    CancelToken? cancelToken,
  }) async {
    if (cancelToken != null && cancelToken.isCancelled) return null;
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return null;

    final sniffProviders = [
      ...StreamProviderConfig.defaultProviders.where((p) => p.id == 'multiembed'),
      ...StreamProviderConfig.defaultProviders.where((p) => p.id == 'vidlink'),
    ];
    for (final provider in sniffProviders) {
      if (cancelToken != null && cancelToken.isCancelled) return null;

      final targetUrl = _buildTargetUrl(
        provider: provider,
        tmdbId: tmdbId,
        isTv: isTv,
        season: season,
        episode: episode,
      );

      if (Platform.isAndroid) {
        try {
          final nativeAttempt = await _sniffSingleProviderNative(
            targetUrl: targetUrl,
            headers: provider.defaultHeaders,
            timeout: perProviderTimeout,
            cancelToken: cancelToken,
          );
          if (nativeAttempt != null) {
            debugPrint('[HeadlessStreamSniffer] Native Android interceptor captured stream from ${provider.name}: ${nativeAttempt.url}');
            return StreamSource(
              url: nativeAttempt.url,
              serverName: '${provider.name} (Native)',
              quality: '1080p',
              headers: nativeAttempt.headers,
            );
          }
          continue;
        } on MissingPluginException {
          // Fall through to Dart WebView sniffer if native channel is unavailable.
        }
      }

      if (cancelToken != null && cancelToken.isCancelled) return null;

      final capturedUrl = await _sniffSingleProvider(
        targetUrl: targetUrl,
        headers: provider.defaultHeaders,
        timeout: perProviderTimeout,
        cancelToken: cancelToken,
      );

      if (capturedUrl != null) {
        debugPrint('[HeadlessStreamSniffer] Captured native stream from ${provider.name}: $capturedUrl');
        return StreamSource(
          url: capturedUrl,
          serverName: '${provider.name} (Native)',
          quality: '1080p',
          headers: provider.defaultHeaders,
        );
      }
    }

    return null;
  }

  String _buildTargetUrl({
    required StreamProviderConfig provider,
    required int tmdbId,
    required bool isTv,
    int? season,
    int? episode,
  }) {
    if (provider.id == 'vidlink') {
      if (isTv && season != null && episode != null) {
        return 'https://vidlink.pro/tv/$tmdbId/$season/$episode?autoplay=true';
      }
      return 'https://vidlink.pro/movie/$tmdbId?autoplay=true';
    }
    if (isTv && season != null && episode != null) {
      return provider.buildTvUrl(tmdbId, season, episode);
    }
    return provider.buildMovieUrl(tmdbId);
  }

  Future<({String url, Map<String, String> headers})?> _sniffSingleProviderNative({
    required String targetUrl,
    required Map<String, String> headers,
    required Duration timeout,
    CancelToken? cancelToken,
  }) async {
    final completer = Completer<({String url, Map<String, String> headers})?>();
    final seenCandidates = <String>{};
    final deadline = DateTime.now().add(timeout);
    bool graceExtended = false;
    Timer? timer;

    if (_activeNativeCancelToken != null && !_activeNativeCancelToken!.isCancelled) {
      _activeNativeCancelToken!.cancel('superseded');
    }
    final myId = ++_activeNativeSniffId;
    final innerToken = CancelToken();
    _activeNativeCancelToken = innerToken;
    cancelToken?.whenCancel.then((_) {
      if (!innerToken.isCancelled) innerToken.cancel('caller_cancelled');
    });

    void finish(({String url, Map<String, String> headers})? result) {
      if (!innerToken.isCancelled) innerToken.cancel('sniff_finished');
      if (!completer.isCompleted) {
        completer.complete(result);
      }
    }

    innerToken.whenCancel.then((_) => finish(null));

    _nativeChannel.setMethodCallHandler((call) async {
      if (call.method != 'onCandidate' || completer.isCompleted || myId != _activeNativeSniffId) return;
      final args = call.arguments;
      if (args is! Map) return;
      final rawUrl = args['url']?.toString().trim() ?? '';
      if (!isNativeSniffCandidate(rawUrl) || !seenCandidates.add(rawUrl)) return;
      debugPrint('[HeadlessStreamSniffer] Native candidate intercepted: $rawUrl');

      final candidateHeaders = sanitizePlaybackHeaders(headers, args['headers']);

      if (!graceExtended) {
        graceExtended = true;
        final graceUntil = DateTime.now().add(const Duration(seconds: 3));
        if (graceUntil.isAfter(deadline)) {
          timer?.cancel();
          timer = Timer(const Duration(seconds: 3), () => finish(null));
        }
      }

      final isHealthy = await verifyCandidateUrl(
        rawUrl,
        headers: candidateHeaders,
        cancelToken: innerToken,
      );
      if (isHealthy) {
        finish((url: rawUrl, headers: candidateHeaders));
      } else {
        debugPrint('[HeadlessStreamSniffer] Native rejected unhealthy candidate: $rawUrl');
      }
    });

    try {
      timer = Timer(timeout, () => finish(null));

      await _nativeChannel.invokeMethod('startSniff', {
        'url': targetUrl,
        'headers': headers,
      });
      return await completer.future;
    } on MissingPluginException {
      rethrow;
    } catch (e) {
      debugPrint('[HeadlessStreamSniffer] Native sniffer error: $e');
      return null;
    } finally {
      timer?.cancel();
      if (!innerToken.isCancelled) innerToken.cancel('sniff_cleanup');
      if (myId == _activeNativeSniffId) {
        _nativeChannel.setMethodCallHandler(null);
        _activeNativeCancelToken = null;
        try {
          await _nativeChannel.invokeMethod('stopSniff');
        } catch (_) {}
      }
    }
  }

  Future<String?> _sniffSingleProvider({
    required String targetUrl,
    required Map<String, String> headers,
    required Duration timeout,
    CancelToken? cancelToken,
  }) async {
    WebViewController? controller;
    final completer = Completer<String?>();
    final seenCandidates = <String>{};
    final innerToken = CancelToken();
    cancelToken?.whenCancel.then((_) {
      if (!innerToken.isCancelled) innerToken.cancel('caller_cancelled');
    });
    Timer? timer;

    void finish(String? url) {
      if (!innerToken.isCancelled) innerToken.cancel('sniff_finished');
      if (!completer.isCompleted) {
        completer.complete(url);
      }
    }

    void handleCandidate(String rawUrl) {
      final url = rawUrl.trim();
      if (completer.isCompleted || !isSniffableMediaUrl(url) || !seenCandidates.add(url)) {
        return;
      }
      verifyCandidateUrl(url, headers: headers, cancelToken: innerToken).then((isHealthy) {
        if (isHealthy) {
          finish(url);
        } else {
          debugPrint('[HeadlessStreamSniffer] Rejected unhealthy candidate: $url');
        }
      });
    }

    try {
      controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setUserAgent(
          'Mozilla/5.0 (Linux; Android 13; Android TV) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
        )
        ..addJavaScriptChannel(
          'NovaSniffer',
          onMessageReceived: (message) {
            handleCandidate(message.message);
          },
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) {
              if (isSniffableMediaUrl(request.url)) {
                handleCandidate(request.url);
                return NavigationDecision.prevent;
              }
              if (request.isMainFrame && !CinemaPlayerScreen.isHostAllowed(request.url)) {
                return NavigationDecision.prevent;
              }
              return NavigationDecision.navigate;
            },
            onPageStarted: (_) {
              if (!completer.isCompleted) {
                try {
                  controller?.runJavaScript(_snifferJs);
                } catch (_) {}
              }
            },
            onPageFinished: (_) {
              if (!completer.isCompleted) {
                try {
                  controller?.runJavaScript(_snifferJs);
                } catch (_) {}
              }
            },
          ),
        );

      if (controller.platform is AndroidWebViewController) {
        (controller.platform as AndroidWebViewController).setMediaPlaybackRequiresUserGesture(false);
      }

      if (cancelToken != null) {
        cancelToken.whenCancel.then((_) => finish(null));
      }

      timer = Timer(timeout, () => finish(null));

      await controller.loadRequest(Uri.parse(targetUrl), headers: headers);
      return await completer.future;
    } catch (e) {
      debugPrint('[HeadlessStreamSniffer] Sniff skipped/error: $e');
      return null;
    } finally {
      timer?.cancel();
      try {
        await controller?.loadRequest(Uri.parse('about:blank'));
      } catch (_) {}
    }
  }
}
