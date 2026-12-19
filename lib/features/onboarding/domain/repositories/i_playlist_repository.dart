import '../models/playlist_source.dart';

abstract class IPlaylistRepository {
  /// Currently active session in memory, if any.
  PlaylistSource? get activeSession;

  /// Connects using Xtream Codes credentials, ingests categories & streams into SQLite.
  Future<PlaylistSource> loginXtream({
    required String serverUrl,
    required String username,
    required String password,
    void Function(String message)? onProgress,
  });

  /// Ingests an M3U playlist from URL or raw text in background Isolate.
  Future<PlaylistSource> ingestM3u({
    required String name,
    required String contentOrUrl,
    bool isUrl = true,
    void Function(String message)? onProgress,
  });

  /// Loads the bundled free legal channels for instant testing.
  Future<PlaylistSource> loadFreeLegalDemo({
    void Function(String message)? onProgress,
  });

  /// Retrieves previously saved session from encrypted vault if available.
  Future<PlaylistSource?> getSavedSession();

  /// Clears stored session credentials from vault and memory.
  Future<void> clearSession();
}
