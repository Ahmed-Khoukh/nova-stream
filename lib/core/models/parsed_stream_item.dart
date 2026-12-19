enum StreamType {
  live,
  movie,
  series,
}

/// ParsedStreamItem represents a normalized media item parsed from M3U or Xtream API.
class ParsedStreamItem {
  final String id;
  final String title;
  final String streamUrl;
  final String? logoUrl;
  final String categoryName;
  final StreamType type;
  final double? rating;
  final int? releaseYear;

  const ParsedStreamItem({
    required this.id,
    required this.title,
    required this.streamUrl,
    this.logoUrl,
    required this.categoryName,
    required this.type,
    this.rating,
    this.releaseYear,
  });

  ParsedStreamItem copyWith({
    String? id,
    String? title,
    String? streamUrl,
    String? logoUrl,
    String? categoryName,
    StreamType? type,
    double? rating,
    int? releaseYear,
  }) {
    return ParsedStreamItem(
      id: id ?? this.id,
      title: title ?? this.title,
      streamUrl: streamUrl ?? this.streamUrl,
      logoUrl: logoUrl ?? this.logoUrl,
      categoryName: categoryName ?? this.categoryName,
      type: type ?? this.type,
      rating: rating ?? this.rating,
      releaseYear: releaseYear ?? this.releaseYear,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'streamUrl': streamUrl,
      'logoUrl': logoUrl,
      'categoryName': categoryName,
      'type': type.name,
      'rating': rating,
      'releaseYear': releaseYear,
    };
  }

  factory ParsedStreamItem.fromMap(Map<String, dynamic> map) {
    return ParsedStreamItem(
      id: map['id'] as String,
      title: map['title'] as String,
      streamUrl: map['streamUrl'] as String,
      logoUrl: map['logoUrl'] as String?,
      categoryName: map['categoryName'] as String? ?? 'General',
      type: StreamType.values.byName(map['type'] as String? ?? 'live'),
      rating: (map['rating'] as num?)?.toDouble(),
      releaseYear: map['releaseYear'] as int?,
    );
  }
}
