import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/headless_stream_sniffer.dart';
import 'package:nova_iptv/features/vod/data/sources/stream_health_checker.dart';

void main() {
  group('HeadlessStreamSniffer', () {
    test('isSniffableMediaUrl accepts valid video manifests/files and rejects ads, subtitles, and static assets', () {
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://cdn.example.com/hls/master.m3u8'), isTrue);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://cdn.example.com/hls/index.m3u8?token=abc123'), isTrue);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://edge.host.net/movie_1080p.mp4?exp=999'), isTrue);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://edge.host.net/video.mkv'), isTrue);

      // Ads / tracking
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://securepubads.g.doubleclick.net/video.mp4'), isFalse);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://www.google-analytics.com/collect.mp4'), isFalse);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://vastlyra.com/ad/clip.m3u8'), isFalse);

      // Subtitles & static assets
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://cdn.example.com/subs/ar.vtt'), isFalse);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://cdn.example.com/subs/ar.srt'), isFalse);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://cdn.example.com/player.js'), isFalse);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://cdn.example.com/poster.jpg'), isFalse);

      // Invalid schemes / HTML pages
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('data:text/html,<script>alert(1)</script>'), isFalse);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('javascript:void(0)'), isFalse);
      expect(HeadlessStreamSniffer.isSniffableMediaUrl('https://vidlink.pro/movie/27205'), isFalse);
    });

    test('sniff returns null gracefully when cancelled or when WebView platform is unavailable', () async {
      final sniffer = HeadlessStreamSniffer();

      final cancelledToken = CancelToken()..cancel('user_cancelled');
      final cancelledRes = await sniffer.sniff(
        tmdbId: 27205,
        isTv: false,
        cancelToken: cancelledToken,
      );
      expect(cancelledRes, isNull);

      final desktopRes = await sniffer.sniff(
        tmdbId: 27205,
        isTv: false,
      );
      expect(desktopRes, isNull);
    });

    test('verifyCandidateUrl rejects HTTP 429 rate-limited MP4 (hakunaymatata regression)', () async {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 429,
                headers: Headers.fromMap({
                  'content-type': ['text/html'],
                }),
              ),
            ),
          ),
        );

      final sniffer = HeadlessStreamSniffer(
        healthChecker: StreamHealthChecker(customDio: dio),
      );
      final isValid = await sniffer.verifyCandidateUrl(
        'https://bcdn4.hakunaymatata.com/resource/18df62aa.mp4?sign=abc',
      );
      expect(isValid, isFalse);
    });

    test('verifyCandidateUrl accepts HTTP 200 m3u8 manifest with HLS content-type', () async {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                headers: Headers.fromMap({
                  'content-type': ['application/vnd.apple.mpegurl'],
                }),
              ),
            ),
          ),
        );

      final sniffer = HeadlessStreamSniffer(
        healthChecker: StreamHealthChecker(customDio: dio),
      );
      final isValid = await sniffer.verifyCandidateUrl(
        'https://cdn.example.com/hls/master.m3u8',
      );
      expect(isValid, isTrue);
    });

    test('isNativeSniffCandidate accepts extensionless proxy/manifest URLs and rejects ts/m4s/ads', () {
      expect(HeadlessStreamSniffer.isNativeSniffCandidate('https://vidlink.pro/api/proxy/abc123?token=xyz'), isTrue);
      expect(HeadlessStreamSniffer.isNativeSniffCandidate('https://worker.host/hls/4k/index'), isTrue);
      expect(HeadlessStreamSniffer.isNativeSniffCandidate('https://cdn.example.com/manifest/video'), isTrue);

      // Segments and static assets must be rejected
      expect(HeadlessStreamSniffer.isNativeSniffCandidate('https://cdn.example.com/hls/seg_001.ts'), isFalse);
      expect(HeadlessStreamSniffer.isNativeSniffCandidate('https://cdn.example.com/hls/init.m4s'), isFalse);
      expect(HeadlessStreamSniffer.isNativeSniffCandidate('https://vidlink.pro/api/proxy/sub.vtt'), isFalse);
      expect(HeadlessStreamSniffer.isNativeSniffCandidate('https://vidlink.pro/assets/proxy.js'), isFalse);
      expect(HeadlessStreamSniffer.isNativeSniffCandidate('https://vastlyra.com/proxy/clip.m3u8'), isFalse);
      expect(HeadlessStreamSniffer.isNativeSniffCandidate('https://vidlink.pro/movie/12345'), isFalse);
    });

    test('sanitizePlaybackHeaders keeps safe headers, normalizes case, and strips Chromium-only headers', () {
      final sanitized = HeadlessStreamSniffer.sanitizePlaybackHeaders(
        const {'Referer': 'https://multiembed.mov/', 'Origin': 'https://multiembed.mov'},
        const {
          'referer': 'https://streamingnow.mov/',
          'User-Agent': 'Mozilla/5.0 Chrome/122.0.0.0',
          'Cookie': 'session=abc',
          'Authorization': 'Bearer tok',
          'Accept-Encoding': 'br, gzip',
          'Sec-Fetch-Mode': 'cors',
          'Host': 'i-cdn-0.hetka452fer.com',
          'Connection': 'keep-alive',
        },
      );

      expect(sanitized['Referer'], 'https://streamingnow.mov/');
      expect(sanitized.containsKey('referer'), isFalse);
      expect(sanitized['Origin'], 'https://multiembed.mov');
      expect(sanitized['User-Agent'], 'Mozilla/5.0 Chrome/122.0.0.0');
      expect(sanitized['Cookie'], 'session=abc');
      expect(sanitized['Authorization'], 'Bearer tok');
      expect(sanitized.containsKey('Accept-Encoding'), isFalse);
      expect(sanitized.containsKey('Sec-Fetch-Mode'), isFalse);
      expect(sanitized.containsKey('Host'), isFalse);
      expect(sanitized.containsKey('Connection'), isFalse);
    });
  });
}
