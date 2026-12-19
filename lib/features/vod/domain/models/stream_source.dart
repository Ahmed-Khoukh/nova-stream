enum StreamAudioType {
  original,
  dubbed,
}

/// Represents a resolved direct media stream for playback in media_kit.
class StreamSource {
  final String url;
  final String serverName;
  final String quality;
  final StreamAudioType audioType;
  final Map<String, String>? headers;
  final String? subtitleUrl;
  final int? latencyMs;
  final List<StreamSource> backupSources;

  const StreamSource({
    required this.url,
    required this.serverName,
    this.quality = '1080p',
    this.audioType = StreamAudioType.original,
    this.headers,
    this.subtitleUrl,
    this.latencyMs,
    this.backupSources = const [],
  });

  /// Approximate vertical pixel resolution for sorting and quality ranking.
  int get qualityRank {
    final lower = quality.toLowerCase();
    if (lower.contains('4k') || lower.contains('2160')) return 2160;
    if (lower.contains('1080')) return 1080;
    if (lower.contains('720')) return 720;
    if (lower.contains('480')) return 480;
    if (lower.contains('360')) return 360;
    return 720;
  }

  StreamSource copyWith({
    String? url,
    String? serverName,
    String? quality,
    StreamAudioType? audioType,
    Map<String, String>? headers,
    String? subtitleUrl,
    int? latencyMs,
    List<StreamSource>? backupSources,
  }) {
    return StreamSource(
      url: url ?? this.url,
      serverName: serverName ?? this.serverName,
      quality: quality ?? this.quality,
      audioType: audioType ?? this.audioType,
      headers: headers ?? this.headers,
      subtitleUrl: subtitleUrl ?? this.subtitleUrl,
      latencyMs: latencyMs ?? this.latencyMs,
      backupSources: backupSources ?? this.backupSources,
    );
  }

  @override
  String toString() =>
      'StreamSource(server: $serverName, quality: $quality, latency: ${latencyMs}ms, audio: $audioType, url: $url)';
}

