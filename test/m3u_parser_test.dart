import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/core/utils/m3u_parser.dart';

void main() {
  group('M3UParser Unit Tests', () {
    test('parses standard M3U content correctly', () async {
      const sampleM3u = '''
#EXTM3U
#EXTINF:-1 tvg-id="beIN1" tvg-name="beIN Sports 1" tvg-logo="http://logos.com/bein1.png" group-title="Sports",beIN SPORTS 1 HD
http://streaming.server.com/live/user/pass/101.m3u8
#EXTINF:-1 tvg-id="Inception" tvg-name="Inception 2010" group-title="Movies",Inception (2010) [4K]
http://streaming.server.com/movie/user/pass/202.mp4
''';

      final items = await M3UParser.parse(sampleM3u);

      expect(items.length, 2);

      // Check first item (Live TV)
      final liveChannel = items[0];
      expect(liveChannel.id, 'beIN1');
      expect(liveChannel.title, 'beIN SPORTS 1 HD');
      expect(liveChannel.streamUrl, 'http://streaming.server.com/live/user/pass/101.m3u8');
      expect(liveChannel.logoUrl, 'http://logos.com/bein1.png');
      expect(liveChannel.categoryName, 'Sports');
      expect(liveChannel.type, StreamType.live);

      // Check second item (Movie VOD)
      final movieItem = items[1];
      expect(movieItem.id, 'Inception');
      expect(movieItem.title, 'Inception (2010) [4K]');
      expect(movieItem.streamUrl, 'http://streaming.server.com/movie/user/pass/202.mp4');
      expect(movieItem.categoryName, 'Movies');
      expect(movieItem.type, StreamType.movie);
    });

    test('returns empty list for empty content', () async {
      final items = await M3UParser.parse('');
      expect(items, isEmpty);
    });

    test('generates unique deterministic IDs for empty tvg-id="" tags without dropping channels', () async {
      const sampleM3u = '''
#EXTM3U
#EXTINF:-1 tvg-id="" tvg-name="" group-title="News",Al Jazeera English
http://stream.aljazeera.net/1.m3u8
#EXTINF:-1 tvg-id="" tvg-name="" group-title="News",BBC News
http://stream.bbc.co.uk/2.m3u8
#EXTINF:-1 tvg-id="" tvg-name="" group-title="News",France 24
http://stream.france24.com/3.m3u8
''';

      final items = await M3UParser.parse(sampleM3u);
      expect(items.length, 3);

      final ids = items.map((e) => e.id).toSet();
      expect(ids.length, 3, reason: 'Every channel must have a unique ID');
      for (final item in items) {
        expect(item.id.isNotEmpty, isTrue);
        expect(item.id, isNot(''));
      }
    });

    test('deduplicates identical tvg-id across different stream quality variants', () async {
      const sampleM3u = '''
#EXTM3U
#EXTINF:-1 tvg-id="bein_sports_1" group-title="Sports",beIN SPORTS 1 HD
http://server.com/live/bein1_hd.m3u8
#EXTINF:-1 tvg-id="bein_sports_1" group-title="Sports",beIN SPORTS 1 4K
http://server.com/live/bein1_4k.m3u8
''';

      final items = await M3UParser.parse(sampleM3u);
      expect(items.length, 2);
      expect(items[0].id, isNot(equals(items[1].id)));
    });

    test('parses EXTGRP tag when group-title is omitted', () async {
      const sampleM3u = '''
#EXTM3U
#EXTINF:-1 tvg-id="skysports",Sky Sports Main Event
#EXTGRP:UK Sports
http://server.com/live/skysports.m3u8
''';

      final items = await M3UParser.parse(sampleM3u);
      expect(items.length, 1);
      expect(items.first.categoryName, 'UK Sports');
    });

    test('preserves commas inside channel title and generates deterministic duplicate IDs', () async {
      const sampleM3u = '''
#EXTM3U
#EXTINF:-1 tvg-id="dup_id" group-title="News, Europe",BBC World, UK
http://server.com/live/bbc_uk.m3u8
#EXTINF:-1 tvg-id="dup_id" group-title="News",BBC World, US
http://server.com/live/bbc_uk.m3u8
''';

      final firstRun = await M3UParser.parse(sampleM3u);
      final secondRun = await M3UParser.parse(sampleM3u);

      expect(firstRun.length, 2);
      expect(firstRun[0].title, 'BBC World, UK');
      expect(firstRun[0].categoryName, 'News, Europe');
      expect(firstRun[1].title, 'BBC World, US');
      expect(firstRun[0].id, isNot(equals(firstRun[1].id)));
      expect(firstRun.map((e) => e.id).toList(), equals(secondRun.map((e) => e.id).toList()));
    });
  });
}
