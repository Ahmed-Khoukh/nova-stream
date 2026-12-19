import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/di/service_locator.dart';
import '../domain/models/playlist_source.dart';
import '../domain/repositories/i_playlist_repository.dart';
import 'auth_state.dart';

class AuthCubit extends Cubit<AuthState> {
  final IPlaylistRepository repository;

  AuthCubit({required this.repository}) : super(const AuthInitial());

  static AuthCubit? maybeOf(BuildContext context) {
    try {
      return BlocProvider.of<AuthCubit>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  static PlaylistSource? activeSessionOf(BuildContext context) {
    final cubit = maybeOf(context);
    if (cubit != null) return cubit.currentSource;
    if (ServiceLocator.instance.isInitialized) {
      return ServiceLocator.instance.playlistRepository.activeSession;
    }
    return null;
  }

  void _safeEmit(AuthState state) {
    if (!isClosed) emit(state);
  }

  PlaylistSource? get currentSource {
    final current = state;
    return current is AuthSuccess ? current.source : repository.activeSession;
  }

  /// Checks whether a valid session was previously saved and restores it.
  Future<bool> checkSavedSession() async {
    _safeEmit(const AuthLoading(statusMessage: 'Restoring session...'));
    try {
      final saved = await repository.getSavedSession();
      if (saved != null) {
        _safeEmit(AuthSuccess(saved));
        return true;
      }
    } catch (e) {
      debugPrint('[AuthCubit] Error checking saved session: $e');
    }
    _safeEmit(const AuthInitial());
    return false;
  }

  /// Logs in via Xtream Codes credentials.
  Future<void> loginXtream({
    required String serverUrl,
    required String username,
    required String password,
  }) async {
    if (state is AuthLoading) return;
    _safeEmit(const AuthLoading(statusMessage: 'Connecting to server...'));
    try {
      final source = await repository.loginXtream(
        serverUrl: serverUrl,
        username: username,
        password: password,
        onProgress: (msg) => _safeEmit(AuthLoading(statusMessage: msg)),
      );
      _safeEmit(AuthSuccess(source));
    } catch (e) {
      _safeEmit(AuthFailure(e.toString()));
    }
  }

  /// Ingests M3U playlist URL or raw text.
  Future<void> ingestM3u({
    required String name,
    required String contentOrUrl,
    bool isUrl = true,
  }) async {
    if (state is AuthLoading) return;
    _safeEmit(const AuthLoading(statusMessage: 'Preparing M3U ingestion...'));
    try {
      final source = await repository.ingestM3u(
        name: name,
        contentOrUrl: contentOrUrl,
        isUrl: isUrl,
        onProgress: (msg) => _safeEmit(AuthLoading(statusMessage: msg)),
      );
      _safeEmit(AuthSuccess(source));
    } catch (e) {
      _safeEmit(AuthFailure(e.toString()));
    }
  }

  /// Loads the free legal starter demo channels.
  Future<void> loadFreeDemo() async {
    if (state is AuthLoading) return;
    _safeEmit(const AuthLoading(statusMessage: 'Loading free starter channels...'));
    try {
      final source = await repository.loadFreeLegalDemo(
        onProgress: (msg) => _safeEmit(AuthLoading(statusMessage: msg)),
      );
      _safeEmit(AuthSuccess(source));
    } catch (e) {
      _safeEmit(AuthFailure(e.toString()));
    }
  }

  /// Re-syncs the active Xtream or M3U playlist using saved credentials.
  Future<void> refreshCurrentSession() async {
    final source = currentSource;
    if (source == null || state is AuthLoading) return;
    if (source.type == PlaylistType.xtream &&
        source.serverUrl != null &&
        source.username != null &&
        source.password != null) {
      await loginXtream(
        serverUrl: source.serverUrl!,
        username: source.username!,
        password: source.password!,
      );
    } else if (source.type == PlaylistType.m3u && source.m3uUrl != null) {
      await ingestM3u(name: source.name, contentOrUrl: source.m3uUrl!, isUrl: true);
    } else if (source.type == PlaylistType.freeDemo) {
      await loadFreeDemo();
    }
  }

  /// Clears saved credentials and resets auth state to initial.
  Future<void> logout() async {
    await repository.clearSession();
    _safeEmit(const AuthInitial());
  }
}
