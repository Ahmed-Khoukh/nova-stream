import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:nova_iptv/core/network/api_client.dart';
import 'package:nova_iptv/features/player/logic/player_stream_helpers.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_source.dart';

void main() {
  group('selectOriginalAudioTrack', () {
    test('ignores sentinel auto/no tracks and avoids false substring matches like french -> en', () {
      const tracks = [
        AudioTrack('auto', null, null),
        AudioTrack('no', null, null),
        AudioTrack('1', 'French Dub', 'fre'),
        AudioTrack('2', 'English Original', 'eng'),
      ];

      final picked = selectOriginalAudioTrack(tracks, 'en');
      expect(picked?.id, '2');
    });

    test('returns null when only sentinels and a single real track exist', () {
      const tracks = [
        AudioTrack('auto', null, null),
        AudioTrack('no', null, null),
        AudioTrack('1', 'High Quality Audio', 'hi'),
      ];

      final picked = selectOriginalAudioTrack(tracks, 'en');
      expect(picked, isNull);
    });

    test('falls back away from Hindi dub to clean track without matching substring hi inside High', () {
      const tracks = [
        AudioTrack('auto', null, null),
        AudioTrack('1', 'Hindi', 'hin'),
        AudioTrack('2', 'High Bitrate Audio', 'und'),
      ];

      final picked = selectOriginalAudioTrack(tracks, 'en');
      expect(picked?.id, '2');
    });
  });

  group('normalizedStreamHost & streamSourceDedupKey', () {
    test('treats rotated CDN shards (s3/s6) with different hashes as the same source key', () {
      const s3 = StreamSource(
        url: 'https://s3.grzcdn.com/hls/hashA/index-v1-a1.m3u8',
        serverName: 'Miravd 1',
        audioType: StreamAudioType.dubbed,
      );
      const s6 = StreamSource(
        url: 'https://s6.grzcdn.com/hls/hashB/index-v1-a1.m3u8',
        serverName: 'Miravd 2',
        audioType: StreamAudioType.dubbed,
      );

      expect(normalizedStreamHost(s3.url), 'grzcdn.com');
      expect(streamSourceDedupKey(s3), streamSourceDedupKey(s6));
    });

    test('normalizes bcdn4 vs bcdn2 while keeping macdn distinct', () {
      expect(normalizedStreamHost('https://bcdn4.hakunaymatata.com/file.mp4'), 'bcdn.hakunaymatata.com');
      expect(normalizedStreamHost('https://bcdn2.hakunaymatata.com/file.mp4'), 'bcdn.hakunaymatata.com');
      expect(normalizedStreamHost('https://macdn.hakunaymatata.com/file.mp4'), 'macdn.hakunaymatata.com');
    });

    test('keeps Original and Dubbed audio variants on the same host distinct', () {
      const orig = StreamSource(
        url: 'https://s5.mwdy.club/hls/orig/index-v1-a1.m3u8',
        serverName: 'Qesset Original',
        audioType: StreamAudioType.original,
      );
      const dub = StreamSource(
        url: 'https://s5.mwdy.club/hls/dub/index-v1-a1.m3u8',
        serverName: 'Qesset Dubbed',
        audioType: StreamAudioType.dubbed,
      );

      expect(streamSourceDedupKey(orig), isNot(equals(streamSourceDedupKey(dub))));
    });
  });

  group('isTorrServerStreamUrl', () {
    test('detects localhost and 127.0.0.1 TorrServer /stream URLs', () {
      expect(isTorrServerStreamUrl('http://127.0.0.1:8090/stream?link=abc&index=1&play'), isTrue);
      expect(isTorrServerStreamUrl('http://localhost:8090/stream?link=abc&index=1&play'), isTrue);
    });

    test('detects LAN configuredBaseUrl matching host and port', () {
      expect(
        isTorrServerStreamUrl(
          'http://192.168.1.50:8090/stream?link=abc&index=1&play',
          configuredBaseUrl: 'http://192.168.1.50:8090',
        ),
        isTrue,
      );
      expect(
        isTorrServerStreamUrl(
          'http://192.168.1.50:9000/stream?link=abc&index=1&play',
          configuredBaseUrl: 'http://192.168.1.50:8090',
        ),
        isFalse,
      );
    });

    test('rejects non-/stream paths and public CDN URLs', () {
      expect(isTorrServerStreamUrl('http://127.0.0.1:8090/echo'), isFalse);
      expect(isTorrServerStreamUrl('https://cdn.example.com/stream/video.mp4'), isFalse);
    });

    test('streamSourceDedupKey keeps distinct magnet hashes separate', () {
      const m1 = StreamSource(
        url: 'magnet:?xt=urn:btih:1111111111111111111111111111111111111111&dn=A',
        serverName: 'TorrServer (1080p • 1.8 GB • 50 seeds)',
        quality: '1080p',
      );
      const m2 = StreamSource(
        url: 'magnet:?xt=urn:btih:2222222222222222222222222222222222222222&dn=B',
        serverName: 'TorrServer (1080p • 3.2 GB • 120 seeds)',
        quality: '1080p',
      );
      expect(streamSourceDedupKey(m1), isNot(equals(streamSourceDedupKey(m2))));
    });
  });

  group('sanitizeStreamUrl', () {
    test('picks highest variant in multi-rate urlset and falls back to n or l', () {
      expect(
        sanitizeStreamUrl('https://s3.grzcdn.com/hls/clip_,l,n,h,.urlset/master.m3u8?t=1'),
        'https://s3.grzcdn.com/hls/clip_h/index-v1-a1.m3u8?t=1',
      );
      expect(
        sanitizeStreamUrl('https://s3.grzcdn.com/hls/clip_,l,n,.urlset/master.m3u8'),
        'https://s3.grzcdn.com/hls/clip_n/index-v1-a1.m3u8',
      );
      expect(
        sanitizeStreamUrl('https://s3.grzcdn.com/hls/clip_,l,.urlset/master.m3u8'),
        'https://s3.grzcdn.com/hls/clip_l/index-v1-a1.m3u8',
      );
    });

    test('unwraps single-hash urlset and leaves plain URLs untouched', () {
      expect(
        sanitizeStreamUrl('https://s3.grzcdn.com/hls/,hashABC,.urlset/master.m3u8?s=9'),
        'https://s3.grzcdn.com/hls/hashABC/index-v1-a1.m3u8?s=9',
      );
      expect(
        sanitizeStreamUrl('https://cdn.example.com/movie.mp4'),
        'https://cdn.example.com/movie.mp4',
      );
    });
  });

  group('buildPlaybackHeaders', () {
    test('populates host headers and preserves caller overrides', () {
      final grz = buildPlaybackHeaders(null, 'https://s2.grzcdn.com/a/index.m3u8');
      expect(grz['User-Agent'], ApiClient.defaultUserAgent);
      expect(grz['Referer'], 'https://miravd.com/');
      expect(grz['Origin'], 'https://miravd.com');

      final mwdy = buildPlaybackHeaders({'Referer': 'https://custom.ref/'}, 'https://s1.mwdy.club/v.m3u8');
      expect(mwdy['Referer'], 'https://custom.ref/');
      expect(mwdy['Origin'], 'https://mwdy.cc');

      final turk = buildPlaybackHeaders(null, 'https://cdn.artrk.online/v.m3u8');
      expect(turk['Referer'], 'https://v.turkvearab.com/');
    });
  });

  group('setKeepScreenOn', () {
    test('reference-counts platform wake-lock calls across nested players', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final calls = <bool>[];
      const channel = MethodChannel('com.ahmedkhoukh.novastream/screen_wake');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setKeepScreenOn') {
          calls.add((call.arguments as Map)['enabled'] as bool);
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      await setKeepScreenOn(true);
      await setKeepScreenOn(true);
      await setKeepScreenOn(false);
      await setKeepScreenOn(false);
      await setKeepScreenOn(false);

      expect(calls, [true, false]);
    });
  });

  group('subtitle font size persistence', () {
    test('defaults to 32, saves updates, and clamps out-of-range values', () async {
      final tempDir = await Directory.systemTemp.createTemp('nova_sub_size_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      expect(await loadSubtitleFontSize(directory: tempDir), defaultSubtitleFontSize);

      await saveSubtitleFontSize(44.0, directory: tempDir);
      expect(await loadSubtitleFontSize(directory: tempDir), 44.0);

      await saveSubtitleFontSize(120.0, directory: tempDir);
      expect(await loadSubtitleFontSize(directory: tempDir), maxSubtitleFontSize);

      await saveSubtitleFontSize(4.0, directory: tempDir);
      expect(await loadSubtitleFontSize(directory: tempDir), minSubtitleFontSize);
    });
  });

  group('resolveSwitchResumeSeconds', () {
    test('handles live, active playback, rapid double-switch, and early switch', () {
      expect(
        resolveSwitchResumeSeconds(
          isLive: true,
          currentPositionSeconds: 1500,
          pendingResumeSeconds: 1200,
        ),
        isNull,
      );
      expect(
        resolveSwitchResumeSeconds(
          isLive: false,
          currentPositionSeconds: 1500,
          pendingResumeSeconds: 600,
        ),
        1500,
      );
      expect(
        resolveSwitchResumeSeconds(
          isLive: false,
          currentPositionSeconds: 0,
          pendingResumeSeconds: 1500,
        ),
        1500,
      );
      expect(
        resolveSwitchResumeSeconds(
          isLive: false,
          currentPositionSeconds: 5,
          pendingResumeSeconds: 10,
        ),
        isNull,
      );
    });
  });
}
