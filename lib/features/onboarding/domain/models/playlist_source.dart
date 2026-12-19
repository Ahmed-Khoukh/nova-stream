enum PlaylistType {
  xtream,
  m3u,
  freeDemo,
}

/// Represents the active connected IPTV source.
class PlaylistSource {
  final String id;
  final String name;
  final PlaylistType type;
  final String? serverUrl;
  final String? username;
  final String? password;
  final String? m3uUrl;
  final DateTime createdAt;
  final DateTime? expiresAt;

  const PlaylistSource({
    required this.id,
    required this.name,
    required this.type,
    this.serverUrl,
    this.username,
    this.password,
    this.m3uUrl,
    required this.createdAt,
    this.expiresAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'serverUrl': serverUrl,
        'username': username,
        'password': password,
        'm3uUrl': m3uUrl,
        'createdAt': createdAt.toIso8601String(),
        'expiresAt': expiresAt?.toIso8601String(),
      };

  factory PlaylistSource.fromJson(Map<String, dynamic> json) => PlaylistSource(
        id: json['id'] as String? ?? 'unknown',
        name: json['name'] as String? ?? 'Unnamed',
        type: PlaylistType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => PlaylistType.freeDemo,
        ),
        serverUrl: json['serverUrl'] as String?,
        username: json['username'] as String?,
        password: json['password'] as String?,
        m3uUrl: json['m3uUrl'] as String?,
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
            : DateTime.now(),
        expiresAt: json['expiresAt'] != null
            ? DateTime.tryParse(json['expiresAt'] as String)
            : null,
      );
}
