/// Models an upstream video provider configuration.
class StreamProviderConfig {
  final String id;
  final String name;
  final String baseUrl;
  final int priority;
  final Map<String, String> defaultHeaders;

  const StreamProviderConfig({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.priority,
    this.defaultHeaders = const {},
  });

  /// Builds the provider target URL for a movie.
  String buildMovieUrl(int tmdbId) => switch (id) {
        'multiembed' => '$baseUrl/?video_id=$tmdbId&tmdb=1',
        'embedsu' => '$baseUrl/embed/movie/$tmdbId',
        'autoembed' => '$baseUrl/embed/movie/$tmdbId',
        'vidlink' => '$baseUrl/movie/$tmdbId',
        'anyembed' => '$baseUrl/embed/tmdb-movie-$tmdbId',
        _ => '$baseUrl/movie/$tmdbId',
      };

  /// Builds the provider target URL for a TV episode.
  String buildTvUrl(int tmdbId, int season, int episode) => switch (id) {
        'multiembed' => '$baseUrl/?video_id=$tmdbId&tmdb=1&s=$season&e=$episode',
        'embedsu' => '$baseUrl/embed/tv/$tmdbId/$season/$episode',
        'autoembed' => '$baseUrl/embed/tv/$tmdbId/$season/$episode',
        'vidlink' => '$baseUrl/tv/$tmdbId/$season/$episode',
        'anyembed' => '$baseUrl/embed/tmdb-tv-$tmdbId-$season-$episode',
        _ => '$baseUrl/tv/$tmdbId/$season/$episode',
      };

  /// Default provider pool configured in priority order.
  /// VidLink FastCDN is prioritized as #1 for clean, modern React/HLS playback without captcha traps.
  static List<StreamProviderConfig> get defaultProviders => const [
        StreamProviderConfig(
          id: 'vidlink',
          name: 'VidLink FastCDN',
          baseUrl: 'https://vidlink.pro',
          priority: 1,
          defaultHeaders: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
            'Referer': 'https://vidlink.pro/',
          },
        ),
        StreamProviderConfig(
          id: 'multiembed',
          name: 'MultiEmbed VIP',
          baseUrl: 'https://multiembed.mov',
          priority: 2,
          defaultHeaders: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
            'Referer': 'https://multiembed.mov/',
          },
        ),
        StreamProviderConfig(
          id: 'anyembed',
          name: 'AnyEmbed Cinema',
          baseUrl: 'https://anyembed.xyz',
          priority: 3,
          defaultHeaders: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
            'Referer': 'https://anyembed.xyz/',
          },
        ),
      ];
}
