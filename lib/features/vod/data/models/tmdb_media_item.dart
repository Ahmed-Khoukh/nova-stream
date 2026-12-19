class TmdbMediaItem {
  static final RegExp _arabicScript = RegExp(r'[\u0600-\u06FF]');

  final int id;
  final String title;
  final String overview;
  final String? posterPath;
  final String? backdropPath;
  final double rating;
  final String releaseDate;
  final bool isMovie;
  final String originalLanguage;
  final String originalTitle;
  final int? runtimeMinutes;
  final String? status;
  final String? digitalReleaseDate;

  const TmdbMediaItem({
    required this.id,
    required this.title,
    required this.overview,
    this.posterPath,
    this.backdropPath,
    required this.rating,
    required this.releaseDate,
    required this.isMovie,
    this.originalLanguage = '',
    this.originalTitle = '',
    this.runtimeMinutes,
    this.status,
    this.digitalReleaseDate,
  });

  String? get posterUrl =>
      posterPath != null ? 'https://image.tmdb.org/t/p/w500$posterPath' : null;

  String? get backdropUrl =>
      backdropPath != null ? 'https://image.tmdb.org/t/p/w1280$backdropPath' : null;

  String get releaseYear {
    if (releaseDate.length >= 4) {
      return releaseDate.substring(0, 4);
    }
    return '';
  }

  /// Whether this media is of Arabic origin (language or script)
  bool get isArabic {
    if (originalLanguage.toLowerCase() == 'ar') return true;
    if (_arabicScript.hasMatch(title)) return true;
    if (_arabicScript.hasMatch(originalTitle)) return true;
    return false;
  }

  /// Whether this media is of Turkish origin
  bool get isTurkish {
    return originalLanguage.toLowerCase() == 'tr';
  }

  /// Best fallback display title in Arabic when available, otherwise standard title
  String get preferredArabicTitle {
    if (_arabicScript.hasMatch(originalTitle)) return originalTitle;
    if (_arabicScript.hasMatch(title)) return title;
    return title;
  }

  /// Whether this media item is an upcoming/unreleased title.
  bool get isUpcoming {
    if (releaseDate.isEmpty) return false;
    final parsed = DateTime.tryParse(releaseDate);
    if (parsed != null) {
      return parsed.isAfter(DateTime.now());
    }
    if (releaseYear.isNotEmpty) {
      final year = int.tryParse(releaseYear);
      if (year != null && year > DateTime.now().year) {
        return true;
      }
    }
    return false;
  }

  /// Whether this media is classified as a short film or featurette (<40 mins).
  bool get isShortFilm {
    if (runtimeMinutes != null && runtimeMinutes! > 0 && runtimeMinutes! < 40) return true;
    return false;
  }

  /// Whether this movie has been officially released on Digital VOD or Home Media.
  bool get isDigitalReleased {
    if (digitalReleaseDate != null && digitalReleaseDate!.isNotEmpty) {
      final parsed = DateTime.tryParse(digitalReleaseDate!);
      if (parsed != null) {
        return !parsed.isAfter(DateTime.now());
      }
    }
    return !isUpcoming;
  }

  TmdbMediaItem copyWith({
    int? id,
    String? title,
    String? overview,
    String? posterPath,
    String? backdropPath,
    double? rating,
    String? releaseDate,
    bool? isMovie,
    String? originalLanguage,
    String? originalTitle,
    int? runtimeMinutes,
    String? status,
    String? digitalReleaseDate,
  }) {
    return TmdbMediaItem(
      id: id ?? this.id,
      title: title ?? this.title,
      overview: overview ?? this.overview,
      posterPath: posterPath ?? this.posterPath,
      backdropPath: backdropPath ?? this.backdropPath,
      rating: rating ?? this.rating,
      releaseDate: releaseDate ?? this.releaseDate,
      isMovie: isMovie ?? this.isMovie,
      originalLanguage: originalLanguage ?? this.originalLanguage,
      originalTitle: originalTitle ?? this.originalTitle,
      runtimeMinutes: runtimeMinutes ?? this.runtimeMinutes,
      status: status ?? this.status,
      digitalReleaseDate: digitalReleaseDate ?? this.digitalReleaseDate,
    );
  }

  factory TmdbMediaItem.fromJson(Map<String, dynamic> json, {required bool isMovie}) {
    final title = isMovie
        ? (json['title'] ?? json['original_title'] ?? 'Unknown Movie')
        : (json['name'] ?? json['original_name'] ?? 'Unknown Show');

    final origTitle = isMovie
        ? (json['original_title'] ?? '').toString()
        : (json['original_name'] ?? '').toString();

    final origLang = (json['original_language'] ?? '').toString();

    final date = isMovie
        ? (json['release_date'] ?? '')
        : (json['first_air_date'] ?? '');

    final voteAverage = json['vote_average'];
    final rating = voteAverage is num ? voteAverage.toDouble() : 0.0;

    int? runtime;
    if (json['runtime'] is num) {
      runtime = (json['runtime'] as num).toInt();
    } else if (json['episode_run_time'] is List && (json['episode_run_time'] as List).isNotEmpty) {
      final first = (json['episode_run_time'] as List).first;
      if (first is num) runtime = first.toInt();
    }

    final status = json['status']?.toString();

    return TmdbMediaItem(
      id: json['id'] as int,
      title: title.toString(),
      overview: (json['overview'] ?? '').toString(),
      posterPath: json['poster_path'] as String?,
      backdropPath: json['backdrop_path'] as String?,
      rating: rating,
      releaseDate: date.toString(),
      isMovie: isMovie,
      originalLanguage: origLang,
      originalTitle: origTitle,
      runtimeMinutes: runtime,
      status: status,
    );
  }
}

class TmdbEpisode {
  final int id;
  final int episodeNumber;
  final int seasonNumber;
  final String name;
  final String overview;
  final double rating;

  const TmdbEpisode({
    required this.id,
    required this.episodeNumber,
    required this.seasonNumber,
    required this.name,
    required this.overview,
    required this.rating,
  });

  factory TmdbEpisode.fromJson(Map<String, dynamic> json) {
    final voteAverage = json['vote_average'];
    final rating = voteAverage is num ? voteAverage.toDouble() : 0.0;

    return TmdbEpisode(
      id: json['id'] as int,
      episodeNumber: json['episode_number'] as int? ?? 1,
      seasonNumber: json['season_number'] as int? ?? 1,
      name: (json['name'] ?? 'Episode ${json['episode_number']}').toString(),
      overview: (json['overview'] ?? '').toString(),
      rating: rating,
    );
  }
}
