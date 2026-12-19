import 'dart:io';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import '../../../../core/network/api_client.dart';
import '../../vod/domain/models/stream_source.dart';

const double defaultSubtitleFontSize = 32.0;
const double minSubtitleFontSize = 18.0;
const double maxSubtitleFontSize = 64.0;

Future<double> loadSubtitleFontSize({Directory? directory}) async {
  try {
    final dir = directory ?? await getApplicationDocumentsDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}subtitle_font_size.txt');
    if (!await file.exists()) return defaultSubtitleFontSize;
    final parsed = double.tryParse((await file.readAsString()).trim());
    if (parsed == null) return defaultSubtitleFontSize;
    return parsed.clamp(minSubtitleFontSize, maxSubtitleFontSize).toDouble();
  } catch (_) {
    return defaultSubtitleFontSize;
  }
}

Future<void> _subtitleSizeSaveChain = Future<void>.value();

Future<void> saveSubtitleFontSize(double size, {Directory? directory}) {
  final next = _subtitleSizeSaveChain.then((_) async {
    try {
      final dir = directory ?? await getApplicationDocumentsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}subtitle_font_size.txt');
      final clamped = size.clamp(minSubtitleFontSize, maxSubtitleFontSize).toDouble();
      await file.writeAsString(clamped.toStringAsFixed(1), flush: true);
    } catch (_) {}
  });
  _subtitleSizeSaveChain = next;
  return next;
}

/// Pure helpers for stream URL unwrapping, CDN playback headers, and native audio selection.
String normalizedStreamHost(String url) {
  var host = (Uri.tryParse(url.trim())?.host ?? '').toLowerCase();
  if (host.isEmpty) return '';
  host = host.replaceFirst(RegExp(r'^s\d+\.'), '');
  final dot = host.indexOf('.');
  if (dot > 0) {
    final firstLabel = host.substring(0, dot).replaceFirst(RegExp(r'\d+$'), '');
    if (firstLabel.isNotEmpty) {
      host = '$firstLabel${host.substring(dot)}';
    }
  }
  return host;
}

String streamSourceDedupKey(StreamSource source) {
  final lowerUrl = source.url.trim().toLowerCase();
  if (lowerUrl.startsWith('magnet:')) {
    final hash = RegExp(r'btih:([a-f0-9]{40})').firstMatch(lowerUrl)?.group(1);
    final id = hash ?? lowerUrl;
    return 'magnet:$id|${source.audioType.name}|${source.quality.toLowerCase()}';
  }
  return '${normalizedStreamHost(source.url)}|${source.audioType.name}|${source.quality.toLowerCase()}';
}

int? resolveSwitchResumeSeconds({
  required bool isLive,
  required int currentPositionSeconds,
  required int? pendingResumeSeconds,
}) {
  if (isLive) return null;
  if (currentPositionSeconds > 10) return currentPositionSeconds;
  if (pendingResumeSeconds != null && pendingResumeSeconds > 10) {
    return pendingResumeSeconds;
  }
  return null;
}

bool isTorrServerStreamUrl(String url, {String? configuredBaseUrl}) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.path.contains('/stream')) return false;
  if (configuredBaseUrl != null && configuredBaseUrl.isNotEmpty) {
    final base = Uri.tryParse(configuredBaseUrl);
    if (base != null && uri.host == base.host && uri.port == base.port) {
      return true;
    }
  }
  return uri.host == '127.0.0.1' || uri.host == 'localhost';
}

const MethodChannel _screenWakeChannel = MethodChannel('com.ahmedkhoukh.novastream/screen_wake');
int _keepScreenOnRefs = 0;

Future<void> setKeepScreenOn(bool enabled) async {
  if (enabled) {
    _keepScreenOnRefs++;
    if (_keepScreenOnRefs != 1) return;
  } else {
    if (_keepScreenOnRefs == 0) return;
    _keepScreenOnRefs--;
    if (_keepScreenOnRefs != 0) return;
  }
  try {
    await _screenWakeChannel.invokeMethod<void>('setKeepScreenOn', {'enabled': enabled});
  } catch (_) {}
}
String sanitizeStreamUrl(String url) {
  if (!url.contains('.urlset') && !url.contains(',')) {
    return url;
  }

  // Format B: https://domain/path/prefix_,l,n,h,.urlset/master.m3u8(?params)?
  final multiRateMatch = RegExp(r'([^/,]+)_,([lnh,]+)\.urlset(?:/master\.m3u8)?(\?[^\s]*)?').firstMatch(url);
  if (multiRateMatch != null) {
    final prefix = multiRateMatch.group(1)!;
    final qualities = multiRateMatch.group(2)!;
    final query = multiRateMatch.group(3) ?? '';
    final chosen = qualities.contains('h') ? 'h' : (qualities.contains('n') ? 'n' : 'l');
    return url.replaceFirst(
      multiRateMatch.group(0)!,
      '${prefix}_$chosen/index-v1-a1.m3u8$query',
    );
  }

  // Format A: https://domain/path/,hash,.urlset/master.m3u8(?params)?
  final singleHashMatch = RegExp(r',([^,]+),\.urlset(?:/master\.m3u8)?(\?[^\s]*)?').firstMatch(url);
  if (singleHashMatch != null) {
    final hash = singleHashMatch.group(1)!;
    final query = singleHashMatch.group(2) ?? '';
    return url.replaceFirst(
      singleHashMatch.group(0)!,
      '$hash/index-v1-a1.m3u8$query',
    );
  }

  return url;
}

Map<String, String> buildPlaybackHeaders(Map<String, String>? inputHeaders, String url) {
  final headers = Map<String, String>.from(inputHeaders ?? {});
  headers.putIfAbsent('User-Agent', () => ApiClient.defaultUserAgent);
  if (url.contains('grzcdn.com')) {
    headers.putIfAbsent('Referer', () => 'https://miravd.com/');
    headers.putIfAbsent('Origin', () => 'https://miravd.com');
  } else if (url.contains('mwdy')) {
    headers.putIfAbsent('Referer', () => 'https://mwdy.cc/');
    headers.putIfAbsent('Origin', () => 'https://mwdy.cc');
  } else if (url.contains('turkvearab') || url.contains('artrk.online')) {
    headers.putIfAbsent('Referer', () => 'https://v.turkvearab.com/');
    headers.putIfAbsent('Origin', () => 'https://v.turkvearab.com');
  }
  return headers;
}

bool _matchesLangToken(String text, Set<String> codes) {
  if (text.isEmpty) return false;
  if (codes.contains(text)) return true;
  for (final code in codes) {
    if (RegExp('(?:^|[^a-z])$code(?:[^a-z]|\$)').hasMatch(text)) {
      return true;
    }
  }
  return false;
}

/// Selects the best original audio track from multi-audio streams, skipping media_kit sentinels ('auto', 'no')
/// and avoiding regional dubs when [originalLanguage] is non-Indian.
AudioTrack? selectOriginalAudioTrack(List<AudioTrack> audioTracks, String? originalLanguage) {
  final realTracks = audioTracks.where((t) => t.id != 'auto' && t.id != 'no').toList();
  if (realTracks.length <= 1) return null;

  final origLang = originalLanguage?.trim().toLowerCase();
  if (origLang == null || origLang.isEmpty) return null;

  final langCodes = <String>{origLang};
  if (origLang == 'ja' || origLang == 'jpn') langCodes.addAll(['ja', 'jpn', 'japanese', 'japan']);
  if (origLang == 'ko' || origLang == 'kor') langCodes.addAll(['ko', 'kor', 'korean', 'korea']);
  if (origLang == 'tr' || origLang == 'tur') langCodes.addAll(['tr', 'tur', 'turkish', 'turk']);
  if (origLang == 'en' || origLang == 'eng') langCodes.addAll(['en', 'eng', 'english']);

  for (final track in realTracks) {
    final trackLang = track.language?.trim().toLowerCase() ?? '';
    final trackTitle = track.title?.trim().toLowerCase() ?? '';
    if (_matchesLangToken(trackLang, langCodes) || _matchesLangToken(trackTitle, langCodes)) {
      return track;
    }
  }

  // Fallback: avoid regional Indian dubs (hi/ta/te) when originalLanguage is non-Indian.
  if (origLang != 'hi' && origLang != 'ta' && origLang != 'te') {
    const dubMarkers = {'hi', 'hin', 'hindi', 'ta', 'tam', 'tamil', 'te', 'tel', 'telugu'};
    for (final track in realTracks) {
      final trackLang = track.language?.trim().toLowerCase() ?? '';
      final trackTitle = track.title?.trim().toLowerCase() ?? '';
      final isDub = _matchesLangToken(trackLang, dubMarkers) || _matchesLangToken(trackTitle, dubMarkers);
      if (!isDub) {
        return track;
      }
    }
  }

  return null;
}
