import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/tv_focusable.dart';
import '../logic/player_stream_helpers.dart';
import '../../onboarding/data/sources/xtream_service.dart';
import '../../vod/domain/models/stream_source.dart';
import '../../vod/data/sources/open_subtitles_service.dart';
import '../../vod/ui/cinema_player_screen.dart';
import 'widgets/player_sheets.dart';

class ProductionPlayerScreen extends StatefulWidget {
  final int? tmdbId;
  final String? streamId;
  final String streamUrl;
  final String title;
  final String categoryName;
  final bool isLive;
  final Map<String, String>? httpHeaders;
  final String? episodeTitle;
  final int? season;
  final int? episode;
  final List<StreamSource>? backupSources;
  final String? subtitleUrl;
  final List<SubtitleItem>? availableSubtitles;
  final String? originalLanguage;
  final List<StreamEntry>? channelList;
  final int? channelIndex;
  final int? expectedDurationMinutes;
  final bool isShortFilm;
  final StreamAudioType primaryAudioType;
  final int? initialPositionSeconds;
  final String? posterUrl;

  const ProductionPlayerScreen({
    super.key,
    this.tmdbId,
    this.streamId,
    required this.streamUrl,
    required this.title,
    this.categoryName = 'General',
    this.isLive = false,
    this.httpHeaders,
    this.episodeTitle,
    this.season,
    this.episode,
    this.backupSources,
    this.subtitleUrl,
    this.availableSubtitles,
    this.originalLanguage,
    this.channelList,
    this.channelIndex,
    this.expectedDurationMinutes,
    this.isShortFilm = false,
    this.primaryAudioType = StreamAudioType.original,
    this.initialPositionSeconds,
    this.posterUrl,
  });

  @override
  State<ProductionPlayerScreen> createState() => _ProductionPlayerScreenState();
}

class _ProductionPlayerScreenState extends State<ProductionPlayerScreen> with WidgetsBindingObserver {
  late final Player _player;
  late final VideoController _videoController;
  final List<StreamSubscription> _subscriptions = [];

  // Dedicated 10-Foot TV Remote Focus Nodes
  late final FocusNode _rootPlayerFocusNode;
  late final FocusNode _playButtonFocusNode;
  late final FocusNode _overlayPrimaryFocusNode;

  late String _activeStreamUrl;
  late String _activeTitle;
  late String _activeCategoryName;
  late Map<String, String>? _activeHttpHeaders;
  late List<StreamSource> _availableSources;
  late int _currentChannelIndex;
  late List<StreamEntry>? _channelList;

  bool _showOsd = true;
  Timer? _osdTimer;

  bool _isPlaying = true;
  bool _isBuffering = true;
  final ValueNotifier<Duration> _positionNotifier = ValueNotifier(Duration.zero);
  Duration _duration = Duration.zero;
  final ValueNotifier<double?> _sliderDragMsNotifier = ValueNotifier<double?>(null);
  DateTime? _lastErrorHandledAt;

  // Stream Auto-Recovery State Machine
  int _retryCount = 0;
  static const int _maxRetries = 3;
  static const int _maxP2pWarmupRetries = 5;
  bool _hasFatalError = false;
  String _statusBannerMessage = '';
  Timer? _reconnectTimer;
  Timer? _stallTimer;

  // In-Player Media Metric Watchdog & Visual Veiling
  static const int _minFeatureFilmDurationMinutes = 40;
  bool _isPreRollVeiled = false;
  bool _isShortMediaWarningActive = false;
  bool _durationWarningDismissed = false;
  Timer? _preRollTimer;

  // Subtitle Synchronization & Original Audio Auto-Selection
  double _subtitleDelaySeconds = 0.0;
  double _subtitleFontSize = defaultSubtitleFontSize;
  bool _audioTrackAutoSelected = false;
  String? _activeSubtitleUrl;
  String? _activeOnlineSubtitleId;
  Timer? _bannerTimer;
  Timer? _progressSaveTimer;
  int? _pendingResumeSeconds;
  bool _didAttemptInitialResume = false;
  bool _isSwitchingSource = false;
  int _openEpoch = 0;
  CancelToken? _serverSearchCancelToken;
  CancelToken? _magnetSwitchCancelToken;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _rootPlayerFocusNode = FocusNode(debugLabel: 'PlayerRootFocus');
    _playButtonFocusNode = FocusNode(debugLabel: 'PlayButtonFocus');
    _overlayPrimaryFocusNode = FocusNode(debugLabel: 'OverlayPrimaryFocus');
    unawaited(loadSubtitleFontSize().then((size) {
      if (mounted && size != _subtitleFontSize) {
        setState(() => _subtitleFontSize = size);
      }
    }));

    _isPreRollVeiled = !widget.isLive;
    if (_isPreRollVeiled) {
      _preRollTimer = Timer(const Duration(milliseconds: 1000), () {
        if (mounted && _isPreRollVeiled) {
          setState(() => _isPreRollVeiled = false);
        }
      });
    }

    _activeStreamUrl = sanitizeStreamUrl(widget.streamUrl);
    _activeTitle = widget.title;
    _activeCategoryName = widget.categoryName;
    _activeHttpHeaders = buildPlaybackHeaders(widget.httpHeaders, _activeStreamUrl);
    _activeSubtitleUrl = widget.subtitleUrl;
    _activeOnlineSubtitleId = (widget.availableSubtitles?.isNotEmpty == true && widget.subtitleUrl != null)
        ? widget.availableSubtitles!.first.id
        : null;
    _channelList = widget.channelList;
    _currentChannelIndex = widget.channelIndex ?? 0;
    _availableSources = [
      StreamSource(
        url: _activeStreamUrl,
        serverName: 'Primary Stream',
        audioType: widget.primaryAudioType,
        headers: _activeHttpHeaders,
      ),
      ...?widget.backupSources?.map(
        (s) => s.copyWith(
          url: sanitizeStreamUrl(s.url),
          headers: buildPlaybackHeaders(s.headers, s.url),
        ),
      ),
    ];

    _player = Player(
      configuration: PlayerConfiguration(
        title: 'NovaStream Cinema Player',
        bufferSize: _isLocalTorrServerUrl(_activeStreamUrl)
            ? 8 * 1024 * 1024
            : 12 * 1024 * 1024,
      ),
    );

    _videoController = VideoController(
      _player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
    );

    _subscriptions.add(
      _player.stream.playing.listen((playing) {
        if (mounted) {
          setState(() {
            _isPlaying = playing;
            if (playing) {
              _retryCount = 0;
              _hasFatalError = false;
              _statusBannerMessage = '';
              _bannerTimer?.cancel();
              _stallTimer?.cancel();
              _tryFallbackResumeIfNeeded();
            }
          });
          if (!playing) {
            _savePlaybackProgress();
          }
        }
      }),
    );

    _subscriptions.add(
      _player.stream.buffering.listen((buffering) {
        if (mounted) {
          setState(() => _isBuffering = buffering);
          if (buffering) {
            _stallTimer?.cancel();
            // Only trigger startup recovery if buffering hangs before playback progresses (or on live TV)
            _stallTimer = Timer(const Duration(seconds: 15), () {
              if (mounted &&
                  _isBuffering &&
                  !_isPlaying &&
                  (widget.isLive || _positionNotifier.value == Duration.zero)) {
                _handleBufferingTimeout();
              }
            });
          } else {
            _stallTimer?.cancel();
          }
        }
      }),
    );

    _subscriptions.add(
      _player.stream.position.listen((pos) {
        if (!mounted || _isSwitchingSource) return;
        _positionNotifier.value = pos;
        final target = _pendingResumeSeconds;
        if (_didAttemptInitialResume && target != null && (pos.inSeconds - target).abs() <= 15) {
          _pendingResumeSeconds = null;
        }
      }),
    );

    _subscriptions.add(
      _player.stream.duration.listen((dur) {
        if (mounted) {
          setState(() => _duration = dur);
          if (_isPlaying) _tryFallbackResumeIfNeeded();

          // In-Player Runtime Watchdog for scraped TMDB Feature Films
          if (widget.tmdbId != null &&
              !widget.isLive &&
              widget.season == null &&
              !widget.isShortFilm &&
              !_durationWarningDismissed &&
              dur > Duration.zero &&
              dur.inMinutes < _minFeatureFilmDurationMinutes) {
            _handleShortMediaDurationDetected(dur);
          }
        }
      }),
    );

    _subscriptions.add(
      _player.stream.tracks.listen((tracks) {
        if (mounted) {
          _autoSelectOriginalAudioTrack(tracks.audio);
        }
      }),
    );

    _subscriptions.add(
      _player.stream.error.listen((err) {
        // Native log messages from libmpv
        debugPrint('MediaKit Native Log: $err');
        final errStr = err.toString().toLowerCase();
        final isUnrecognizedFormat = errStr.contains('failed to recognize file format');
        if (isUnrecognizedFormat ||
            errStr.contains('failed to open') ||
            errStr.contains('cannot open') ||
            errStr.contains('connection refused') ||
            errStr.contains('server returned 404') ||
            errStr.contains('server returned 403')) {
          final withinErrorDebounce = _lastErrorHandledAt != null &&
              DateTime.now().difference(_lastErrorHandledAt!).inMilliseconds < 250;
          if (_reconnectTimer?.isActive == true || withinErrorDebounce) {
            return;
          }
          _lastErrorHandledAt = DateTime.now();
          if (!isUnrecognizedFormat &&
              mounted &&
              _isLocalTorrServerUrl(_activeStreamUrl) &&
              _retryCount < _maxP2pWarmupRetries) {
            _retryCount++;
            setState(() {
              _statusBannerMessage = 'Warming up P2P stream (Attempt $_retryCount/$_maxP2pWarmupRetries)...';
            });
            _reconnectTimer?.cancel();
            _reconnectTimer = Timer(const Duration(seconds: 2), () {
              if (mounted && !_hasFatalError) {
                unawaited(_reopenCurrentStream());
              }
            });
            return;
          }
          final nextSource = _nextSameAudioBackup();
          if (nextSource != null) {
            debugPrint('[NovaPlayer] Fatal stream error, auto-failover to backup: ${nextSource.serverName}');
            _switchSource(nextSource, isAutoFailover: true);
          } else if (mounted && !_hasFatalError) {
            _bannerTimer?.cancel();
            setState(() {
              _hasFatalError = true;
              _statusBannerMessage = 'Stream playback failed ($err). Please try again or switch sources.';
            });
            _focusOverlayPrimaryButton();
          }
        }
      }),
    );

    if (!widget.isLive) {
      if (widget.initialPositionSeconds != null && widget.initialPositionSeconds! > 10) {
        _pendingResumeSeconds = widget.initialPositionSeconds;
      }
      _progressSaveTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (mounted && _isPlaying) _savePlaybackProgress();
      });
    }

    // Configure mpv seek/cache properties before opening playback
    unawaited(setKeepScreenOn(true));
    unawaited(_openInitialStream());
    _startOsdTimeout();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _showOsd && !_hasFatalError && !_isShortMediaWarningActive) {
        _playButtonFocusNode.requestFocus();
      }
    });
  }

  void _focusOverlayPrimaryButton() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (_hasFatalError || _isShortMediaWarningActive)) {
        _overlayPrimaryFocusNode.requestFocus();
      }
    });
  }

  void _tryFallbackResumeIfNeeded() {
    if (widget.isLive ||
        _isSwitchingSource ||
        !_isPlaying ||
        _didAttemptInitialResume ||
        _pendingResumeSeconds == null) {
      return;
    }
    final target = _pendingResumeSeconds!;
    if (_duration.inSeconds <= target + 5) return;
    _didAttemptInitialResume = true;
    final epoch = _openEpoch;
    Future.delayed(const Duration(milliseconds: 450), () {
      if (!mounted || epoch != _openEpoch || _pendingResumeSeconds == null) return;
      final targetDuration = Duration(seconds: target);
      unawaited(_player.seek(targetDuration));
      _showTransientBanner('Resuming from ${_formatDuration(targetDuration)}');
      Future.delayed(const Duration(milliseconds: 1200), () {
        if (!mounted || epoch != _openEpoch || _pendingResumeSeconds != target) return;
        if (_positionNotifier.value.inSeconds < 10) {
          unawaited(_player.seek(targetDuration));
        }
        _pendingResumeSeconds = null;
      });
    });
  }

  void _savePlaybackProgress() {
    if (!ServiceLocator.instance.isInitialized || widget.isLive) return;
    final targetId = widget.streamId;
    if (targetId == null || targetId.isEmpty) return;
    final posSeconds = _positionNotifier.value.inSeconds;
    final durSeconds = _duration.inSeconds;
    if (posSeconds <= 10 || durSeconds <= 0) return;
    if (_pendingResumeSeconds != null && posSeconds < _pendingResumeSeconds! - 15) return;

    final cleanTitle = _activeTitle.replaceFirst(RegExp(r'\s*-\s*الحلقة\s*\d+\s*$'), '').trim();
    final isXtreamEpisode = targetId.startsWith('xt_') && targetId.contains('_ep_');
    final safeStreamUrl = XtreamService.toStoredStreamUrl(
      _activeStreamUrl,
      ServiceLocator.instance.playlistRepository.activeSession,
    );
    unawaited(
      ServiceLocator.instance.database.upsertPlaybackPosition(
        id: targetId,
        title: cleanTitle.isEmpty ? _activeTitle : cleanTitle,
        streamUrl: safeStreamUrl,
        logoUrl: widget.posterUrl,
        categoryName: _activeCategoryName,
        streamType: isXtreamEpisode ? 'xtream_episode' : 'cinema',
        positionSeconds: posSeconds,
        durationSeconds: durSeconds,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _savePlaybackProgress();
    }
  }

  Future<void> _openInitialStream() async {
    await _configureMpvSeekCache();
    if (!mounted) return;
    if (!widget.isLive &&
        _pendingResumeSeconds == null &&
        widget.streamId != null &&
        widget.streamId!.isNotEmpty &&
        ServiceLocator.instance.isInitialized) {
      try {
        final saved = await ServiceLocator.instance.database.getPlaybackPosition(widget.streamId!);
        if (mounted && saved > 10) _pendingResumeSeconds = saved;
      } catch (_) {}
    }
    if (!mounted) return;
    await _reopenCurrentStream();
  }

  StreamAudioType get _activeAudioType {
    final idx = _availableSources.indexWhere((s) => s.url == _activeStreamUrl);
    return idx >= 0 ? _availableSources[idx].audioType : widget.primaryAudioType;
  }

  Future<void> _reopenCurrentStream() async {
    final epoch = ++_openEpoch;
    try {
      await _player.open(
        Media(_activeStreamUrl, httpHeaders: _activeHttpHeaders),
      );
      if (!mounted || epoch != _openEpoch) return;
      if (_activeAudioType == StreamAudioType.dubbed) {
        await _player.setSubtitleTrack(SubtitleTrack.no());
      } else if (_activeSubtitleUrl != null && _activeSubtitleUrl!.isNotEmpty) {
        await _player.setSubtitleTrack(
          SubtitleTrack.uri(_activeSubtitleUrl!, title: 'Arabic (Online)', language: 'ara'),
        );
      }
      if (!mounted || epoch != _openEpoch) return;
      _isSwitchingSource = false;
      if (_isPlaying && _duration > Duration.zero) {
        _tryFallbackResumeIfNeeded();
      }
    } catch (e) {
      if (epoch == _openEpoch) _isSwitchingSource = false;
      debugPrint('[NovaPlayer] Error reopening stream: $e');
    }
  }

  bool _isLocalTorrServerUrl(String url) {
    final configuredBaseUrl = ServiceLocator.instance.isInitialized
        ? ServiceLocator.instance.torrServerProvider.baseUrl
        : null;
    return isTorrServerStreamUrl(url, configuredBaseUrl: configuredBaseUrl);
  }

  StreamSource? _nextSameAudioBackup({StreamSource? afterSource}) {
    final anchorUrl = afterSource?.url ?? _activeStreamUrl;
    final currentIndex = _availableSources.indexWhere((s) => s.url == anchorUrl);
    if (currentIndex < 0) return null;
    final activeAudioType = _availableSources[currentIndex].audioType;
    for (int i = currentIndex + 1; i < _availableSources.length; i++) {
      if (_availableSources[i].audioType == activeAudioType) {
        return _availableSources[i];
      }
    }
    return null;
  }

  Future<void> _removeActiveTorrServerIfAny({String? skipHash}) async {
    if (!ServiceLocator.instance.isInitialized || !_isLocalTorrServerUrl(_activeStreamUrl)) {
      return;
    }
    final oldHash = Uri.tryParse(_activeStreamUrl)?.queryParameters['link'];
    if (oldHash != null && oldHash.isNotEmpty && oldHash.toLowerCase() != skipHash?.toLowerCase()) {
      await ServiceLocator.instance.torrServerProvider.removeTorrent(oldHash);
    }
  }

  Future<void> _activateAndSwitchMagnet(
    StreamSource magnetSource, {
    bool isAutoFailover = false,
  }) async {
    if (!ServiceLocator.instance.isInitialized) return;
    _magnetSwitchCancelToken?.cancel('new_magnet_switch');
    final token = CancelToken();
    _magnetSwitchCancelToken = token;

    _showTransientBanner('Loading ${magnetSource.serverName}...');
    final isTv = !widget.isLive && (widget.season != null || widget.episode != null);
    final resolved = await ServiceLocator.instance.torrServerProvider.activateMagnet(
      magnetSource: magnetSource,
      displayTitle: _activeTitle,
      isTv: isTv,
      season: widget.season,
      episode: widget.episode,
      cancelToken: token,
    );
    if (!mounted || token.isCancelled) return;

    if (resolved == null) {
      if (isAutoFailover) {
        final nextBackup = _nextSameAudioBackup(afterSource: magnetSource);
        if (nextBackup != null) {
          _switchSource(nextBackup, isAutoFailover: true);
          return;
        }
        _bannerTimer?.cancel();
        setState(() {
          _hasFatalError = true;
          _statusBannerMessage = 'Torrent unavailable for this title/episode. Try Rescue or another server.';
        });
        _focusOverlayPrimaryButton();
      } else {
        _showTransientBanner('Torrent unavailable for this title/episode');
      }
      return;
    }

    final newHash = Uri.tryParse(resolved.url)?.queryParameters['link'];
    unawaited(_removeActiveTorrServerIfAny(skipHash: newHash));

    final sanitized = sanitizeStreamUrl(resolved.url);
    final updated = resolved.copyWith(url: sanitized);
    setState(() {
      final idx = _availableSources.indexWhere((s) => s.url == magnetSource.url);
      if (idx >= 0) {
        _availableSources[idx] = updated;
      }
    });
    _switchSource(updated);
  }

  void _switchSource(StreamSource source, {bool isAutoFailover = false}) {
    _reconnectTimer?.cancel();
    _stallTimer?.cancel();
    if (source.url.toLowerCase().startsWith('magnet:')) {
      unawaited(_activateAndSwitchMagnet(source, isAutoFailover: isAutoFailover));
      return;
    }
    final sanitizedUrl = sanitizeStreamUrl(source.url);
    final headers = buildPlaybackHeaders(source.headers, sanitizedUrl);
    if (_activeStreamUrl == sanitizedUrl) return;
    _pendingResumeSeconds = resolveSwitchResumeSeconds(
      isLive: widget.isLive,
      currentPositionSeconds: _positionNotifier.value.inSeconds,
      pendingResumeSeconds: _pendingResumeSeconds,
    );
    _didAttemptInitialResume = false;
    _isSwitchingSource = true;
    _positionNotifier.value = Duration.zero;
    if (!_isLocalTorrServerUrl(sanitizedUrl)) {
      unawaited(_removeActiveTorrServerIfAny());
    }
    _sliderDragMsNotifier.value = null;
    setState(() {
      _activeStreamUrl = sanitizedUrl;
      _activeHttpHeaders = headers;
      _duration = Duration.zero;
      _isPlaying = false;
      _isBuffering = true;
      _retryCount = 0;
      _hasFatalError = false;
      _audioTrackAutoSelected = false;
      _statusBannerMessage = 'Switched to server: ${source.serverName}';
    });
    unawaited(_reopenCurrentStream());
    _startOsdTimeout();
  }

  void _handleBufferingTimeout() {
    if (_hasFatalError || !mounted) return;

    if (_retryCount < _maxRetries) {
      _retryCount++;
      final delaySeconds = 1 << (_retryCount - 1);
      setState(() {
        _statusBannerMessage = 'Buffering timeout. Reconnecting in ${delaySeconds}s (Attempt $_retryCount/$_maxRetries)...';
      });

      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
        if (mounted) {
          _pendingResumeSeconds = resolveSwitchResumeSeconds(
            isLive: widget.isLive,
            currentPositionSeconds: _positionNotifier.value.inSeconds,
            pendingResumeSeconds: _pendingResumeSeconds,
          );
          _didAttemptInitialResume = false;
          unawaited(_reopenCurrentStream());
        }
      });
    } else {
      // Check for available same-audio backup sources before fatal abort
      final nextSource = _nextSameAudioBackup();
      if (nextSource != null) {
        debugPrint('[NovaPlayer] Stream buffering timed out, auto-failover to backup: ${nextSource.serverName}');
        _switchSource(nextSource, isAutoFailover: true);
        return;
      }

      setState(() {
        _hasFatalError = true;
        _statusBannerMessage = 'Stream timed out after $_maxRetries attempts. The stream may be offline or unreachable.';
      });
      _focusOverlayPrimaryButton();
    }
  }

  int? get _resolvedTmdbId {
    if (widget.tmdbId != null) return widget.tmdbId;
    final streamId = widget.streamId;
    if (streamId != null && streamId.startsWith('tmdb_')) {
      final match = RegExp(r'^tmdb_(\d+)').firstMatch(streamId);
      if (match != null) return int.tryParse(match.group(1)!);
    }
    return null;
  }

  void _rescueToWebPlayer() {
    final tmdbId = _resolvedTmdbId;
    if (tmdbId == null) return;
    try {
      context.pushReplacement(
        '/cinema-player',
        extra: {
          'tmdbId': tmdbId,
          'title': _activeTitle,
          'isTv': !widget.isLive && (widget.season != null || widget.episode != null),
          'season': widget.season,
          'episode': widget.episode,
          'episodeTitle': widget.episodeTitle,
        },
      );
    } catch (_) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => CinemaPlayerScreen(
            tmdbId: tmdbId,
            title: _activeTitle,
            isTv: !widget.isLive && (widget.season != null || widget.episode != null),
            season: widget.season,
            episode: widget.episode,
            episodeTitle: widget.episodeTitle,
          ),
        ),
      );
    }
  }

  void _handleShortMediaDurationDetected(Duration dur) {
    if (_isShortMediaWarningActive || _hasFatalError) return;
    _player.pause();
    setState(() {
      _isPlaying = false;
      _isShortMediaWarningActive = true;
      _isPreRollVeiled = false;
      _statusBannerMessage =
          'Short video detected (${dur.inMinutes} mins). A theatrical feature film is typically ≥ 40 mins. This may be a preview or clip.';
    });
    _focusOverlayPrimaryButton();
  }

  void _playAnywayOverride() {
    setState(() {
      _isShortMediaWarningActive = false;
      _durationWarningDismissed = true;
      _statusBannerMessage = '';
    });
    _player.play();
  }

  void _manualRetry() {
    _pendingResumeSeconds = resolveSwitchResumeSeconds(
      isLive: widget.isLive,
      currentPositionSeconds: _positionNotifier.value.inSeconds,
      pendingResumeSeconds: _pendingResumeSeconds,
    );
    _didAttemptInitialResume = false;
    setState(() {
      _retryCount = 0;
      _hasFatalError = false;
      _statusBannerMessage = 'Retrying stream connection...';
    });
    unawaited(_reopenCurrentStream());
    _startOsdTimeout();
  }

  void _zapChannel(int delta) {
    if (_channelList == null || _channelList!.isEmpty) return;
    _reconnectTimer?.cancel();
    _stallTimer?.cancel();
    int nextIndex = _currentChannelIndex + delta;
    if (nextIndex < 0) {
      nextIndex = _channelList!.length - 1;
    } else if (nextIndex >= _channelList!.length) {
      nextIndex = 0;
    }
    final nextChannel = _channelList![nextIndex];
    final activeSession = ServiceLocator.instance.isInitialized
        ? ServiceLocator.instance.playlistRepository.activeSession
        : null;
    final resolvedUrl = XtreamService.resolveStreamUrl(nextChannel.streamUrl, activeSession);
    final sanitizedUrl = sanitizeStreamUrl(resolvedUrl);
    final headers = buildPlaybackHeaders(widget.httpHeaders, sanitizedUrl);
    final hlsBackup = XtreamService.hlsBackupForLiveUrl(sanitizedUrl);
    setState(() {
      _currentChannelIndex = nextIndex;
      _activeStreamUrl = sanitizedUrl;
      _activeHttpHeaders = headers;
      _activeTitle = nextChannel.title;
      _activeCategoryName = nextChannel.categoryName;
      _availableSources = [
        StreamSource(
          url: sanitizedUrl,
          serverName: 'Primary Stream',
          headers: headers,
        ),
        if (hlsBackup != null)
          StreamSource(
            url: hlsBackup,
            serverName: 'Xtream HLS',
            quality: 'HD',
            headers: buildPlaybackHeaders(widget.httpHeaders, hlsBackup),
          ),
      ];
      _retryCount = 0;
      _hasFatalError = false;
      _statusBannerMessage = 'Channel: ${nextChannel.title}';
    });
    _player.open(Media(_activeStreamUrl, httpHeaders: _activeHttpHeaders));
    _startOsdTimeout();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _savePlaybackProgress();

    for (final s in _subscriptions) {
      s.cancel();
    }
    _stallTimer?.cancel();
    _reconnectTimer?.cancel();
    _osdTimer?.cancel();
    _preRollTimer?.cancel();
    _bannerTimer?.cancel();
    _progressSaveTimer?.cancel();
    _serverSearchCancelToken?.cancel('player_disposed');
    _magnetSwitchCancelToken?.cancel('player_disposed');
    _positionNotifier.dispose();
    _sliderDragMsNotifier.dispose();
    _rootPlayerFocusNode.dispose();
    _playButtonFocusNode.dispose();
    _overlayPrimaryFocusNode.dispose();
    _player.dispose();
    unawaited(_removeActiveTorrServerIfAny());
    unawaited(setKeepScreenOn(false));
    super.dispose();
  }

  void _showOsdControls() {
    if (_hasFatalError) return;
    setState(() => _showOsd = true);
    _startOsdTimeout();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _showOsd && !_hasFatalError) {
        _playButtonFocusNode.requestFocus();
      }
    });
  }

  void _hideOsdControls() {
    if (!_showOsd) return;
    setState(() => _showOsd = false);
    _osdTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _rootPlayerFocusNode.requestFocus();
      }
    });
  }

  void _startOsdTimeout() {
    _osdTimer?.cancel();
    _osdTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isPlaying && _showOsd && !_hasFatalError) {
        _hideOsdControls();
      }
    });
  }

  void _toggleOsd() {
    if (_hasFatalError) return;
    if (_showOsd) {
      _hideOsdControls();
    } else {
      _showOsdControls();
    }
  }

  Future<void> _configureMpvSeekCache() async {
    final dynamic platform = _player.platform;
    if (platform == null) return;
    const props = {
      'cache-on-disk': 'no',
      'hr-seek': 'no',
      'hr-seek-framedrop': 'yes',
      'hwdec': 'mediacodec,mediacodec-copy,auto-safe',
      'framedrop': 'vo',
      'vd-lavc-fast': 'yes',
      'scale': 'bilinear',
      'video-sync': 'audio',
      'demuxer-readahead-secs': '15',
    };
    for (final entry in props.entries) {
      try {
        await platform.setProperty(entry.key, entry.value);
      } catch (_) {}
    }
  }

  void _seekBy(int seconds) {
    _pendingResumeSeconds = null;
    final target = _positionNotifier.value + Duration(seconds: seconds);
    final clamped = target < Duration.zero ? Duration.zero : (target > _duration ? _duration : target);
    _player.seek(clamped);
    _startOsdTimeout();
  }

  void _autoSelectOriginalAudioTrack(List<AudioTrack> audioTracks) {
    if (_audioTrackAutoSelected) return;
    final selected = selectOriginalAudioTrack(audioTracks, widget.originalLanguage);
    if (selected != null) {
      debugPrint(
        '[NovaPlayer] Auto-selected audio track (${selected.language ?? selected.title ?? selected.id}) for ${widget.originalLanguage}',
      );
      _player.setAudioTrack(selected);
      _audioTrackAutoSelected = true;
    }
  }

  void _showTransientBanner(String message) {
    _bannerTimer?.cancel();
    setState(() => _statusBannerMessage = message);
    _bannerTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_hasFatalError && _statusBannerMessage == message) {
        setState(() => _statusBannerMessage = '');
      }
    });
  }

  Future<double> _adjustSubtitleDelay(double delta) async {
    final newDelay = (_subtitleDelaySeconds + delta).clamp(-10.0, 10.0);
    setState(() => _subtitleDelaySeconds = newDelay);
    _showTransientBanner('Subtitle Delay: ${newDelay >= 0 ? "+" : ""}${newDelay.toStringAsFixed(1)}s');
    try {
      await (_player.platform as dynamic)?.command(['set', 'sub-delay', newDelay.toString()]);
    } catch (e) {
      debugPrint('[NovaPlayer] Subtitle delay error: $e');
    }
    return newDelay;
  }

  Future<double> _resetSubtitleDelay() async {
    setState(() => _subtitleDelaySeconds = 0.0);
    _showTransientBanner('Subtitle Delay: 0.0s (Reset)');
    try {
      await (_player.platform as dynamic)?.command(['set', 'sub-delay', '0']);
    } catch (e) {
      debugPrint('[NovaPlayer] Subtitle delay reset error: $e');
    }
    return 0.0;
  }

  double _setSubtitleFontSize(double targetSize, String bannerLabel) {
    final nextSize = targetSize.clamp(minSubtitleFontSize, maxSubtitleFontSize).toDouble();
    setState(() => _subtitleFontSize = nextSize);
    _showTransientBanner(bannerLabel.replaceFirst('{size}', '${nextSize.round()}'));
    unawaited(saveSubtitleFontSize(nextSize));
    return nextSize;
  }

  void _showAudioTrackSelector() {
    final audioTracks = _player.state.tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    _osdTimer?.cancel();
    showPlayerAudioSheet(
      context: context,
      audioTracks: audioTracks,
      selectedTrackId: _player.state.track.audio.id,
      availableSources: _availableSources,
      activeStreamUrl: _activeStreamUrl,
      onSwitchSource: _switchSource,
      onSelectAudioTrack: (track) => _player.setAudioTrack(track),
    ).whenComplete(() {
      if (mounted && _showOsd && !_hasFatalError) _startOsdTimeout();
    });
  }

  void _showSubtitleSelector() {
    final subTracks = _player.state.tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    _osdTimer?.cancel();
    showPlayerSubtitleSheet(
      context: context,
      subTracks: subTracks,
      onlineSubs: widget.availableSubtitles ?? const [],
      currentSubId: _player.state.track.subtitle.id,
      activeSubtitleUrl: _activeSubtitleUrl,
      activeOnlineSubtitleId: _activeOnlineSubtitleId,
      initialSubtitleDelaySeconds: _subtitleDelaySeconds,
      initialSubtitleFontSize: _subtitleFontSize,
      onAdjustSubtitleDelay: _adjustSubtitleDelay,
      onResetSubtitleDelay: _resetSubtitleDelay,
      onSetSubtitleFontSize: _setSubtitleFontSize,
      onDisableSubtitles: () {
        if (!mounted) return;
        setState(() {
          _activeSubtitleUrl = null;
          _activeOnlineSubtitleId = null;
        });
        _player.setSubtitleTrack(SubtitleTrack.no());
      },
      onSelectOnlineSubtitle: (onlineSub, resolvedUrl) {
        if (!mounted) return;
        setState(() {
          _activeSubtitleUrl = resolvedUrl;
          _activeOnlineSubtitleId = onlineSub.id;
        });
        _player.setSubtitleTrack(
          SubtitleTrack.uri(
            resolvedUrl,
            title: onlineSub.displayTitle,
            language: 'ara',
          ),
        );
      },
      onSelectEmbeddedSubtitle: (track) {
        if (!mounted) return;
        setState(() {
          _activeSubtitleUrl = null;
          _activeOnlineSubtitleId = null;
        });
        _player.setSubtitleTrack(track);
      },
      onShowBanner: _showTransientBanner,
    ).whenComplete(() {
      if (mounted && _showOsd && !_hasFatalError) _startOsdTimeout();
    });
  }

  Future<int> _fetchAdditionalServers() async {
    final tmdbId = _resolvedTmdbId;
    if (widget.isLive || tmdbId == null || !ServiceLocator.instance.isInitialized) {
      return 0;
    }

    _serverSearchCancelToken?.cancel('new_search');
    final token = CancelToken();
    _serverSearchCancelToken = token;

    final baseTitle = _activeTitle.replaceFirst(RegExp(r'\s*-\s*الحلقة\s*\d+.*$'), '').trim();
    final isTv = widget.season != null || widget.episode != null;
    final isTurkishOrArabic = _activeCategoryName == 'Turkish Drama' ||
        _activeCategoryName == 'Arabic Series' ||
        _activeCategoryName == 'Arabic Cinema' ||
        widget.originalLanguage == 'tr' ||
        widget.originalLanguage == 'ar';
    final isTurkishContent = _activeCategoryName == 'Turkish Drama' || widget.originalLanguage == 'tr';

    try {
      final racerFuture = ServiceLocator.instance.streamRacerService.collectAll(
        tmdbId: tmdbId,
        title: baseTitle,
        isTv: isTv,
        season: widget.season,
        episode: widget.episode,
        expectedRuntimeMinutes: widget.expectedDurationMinutes,
        isShortFilm: widget.isShortFilm,
        originalLanguage: widget.originalLanguage,
        excludeProviderIds: isTurkishOrArabic ? const {'turkish_arab_drama'} : const {},
        timeout: const Duration(seconds: 6),
        cancelToken: token,
      );

      final communityFuture = isTurkishOrArabic
          ? ServiceLocator.instance.communityStreamResolver
              .resolveStream(
                title: baseTitle,
                isTv: isTv,
                season: widget.season,
                episode: widget.episode,
                isTurkish: isTurkishContent,
                originalLanguage: widget.originalLanguage,
                allowDubbedFallback: isTurkishContent,
                cancelToken: token,
              )
              .timeout(const Duration(seconds: 7), onTimeout: () => null)
              .catchError((_) => null)
          : Future.value(null);

      final results = await Future.wait<dynamic>([racerFuture, communityFuture]);
      if (!mounted || token.isCancelled) return 0;

      final collected = <StreamSource>[
        ...(results[0] as List<StreamSource>),
      ];
      final communitySource = results[1] as StreamSource?;
      if (communitySource != null) {
        collected.add(communitySource);
        collected.addAll(communitySource.backupSources);
      }

      final updatedSources = List<StreamSource>.from(_availableSources);
      final existingUrls = updatedSources.map((s) => sanitizeStreamUrl(s.url)).toSet();
      final existingKeyIndex = <String, int>{};
      for (int i = 0; i < updatedSources.length; i++) {
        existingKeyIndex.putIfAbsent(streamSourceDedupKey(updatedSources[i]), () => i);
      }

      int addedCount = 0;
      bool refreshedAny = false;
      for (final s in collected) {
        final sanitized = sanitizeStreamUrl(s.url);
        if (existingUrls.contains(sanitized)) continue;

        final key = streamSourceDedupKey(s);
        final existingIdx = existingKeyIndex[key];
        if (existingIdx != null) {
          if (sanitizeStreamUrl(updatedSources[existingIdx].url) != _activeStreamUrl) {
            updatedSources[existingIdx] = s.copyWith(url: sanitized);
            existingUrls.add(sanitized);
            refreshedAny = true;
          }
        } else {
          existingKeyIndex[key] = updatedSources.length;
          existingUrls.add(sanitized);
          updatedSources.add(s.copyWith(url: sanitized));
          addedCount++;
        }
      }

      if ((addedCount > 0 || refreshedAny) && mounted) {
        setState(() {
          _availableSources = updatedSources;
        });
      }
      return addedCount;
    } catch (_) {
      return 0;
    }
  }

  void _showServerSelector() {
    _osdTimer?.cancel();
    showPlayerServerSheet(
      context: context,
      getAvailableSources: () => _availableSources,
      activeStreamUrl: _activeStreamUrl,
      canSearchAdditionalServers: !widget.isLive && _resolvedTmdbId != null,
      onSwitchSource: _switchSource,
      onFetchAdditionalServers: _fetchAdditionalServers,
      onRescueToWebPlayer: _rescueToWebPlayer,
    ).whenComplete(() {
      if (mounted && _showOsd && !_hasFatalError) _startOsdTimeout();
    });
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours > 0 ? '${d.inHours}:' : ''}$minutes:$seconds';
  }

  KeyEventResult _handlePlayerKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    // 1. Dedicated physical media keys (always perform direct action)
    if (key == LogicalKeyboardKey.mediaPlayPause) {
      _player.playOrPause();
      _startOsdTimeout();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlay) {
      _player.play();
      _startOsdTimeout();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPause) {
      _player.pause();
      _startOsdTimeout();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaRewind) {
      _seekBy(-10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      _seekBy(30);
      return KeyEventResult.handled;
    }

    // Allow D-Pad focus traversal inside fatal error and short-video modal overlays
    if (_hasFatalError || _isShortMediaWarningActive) {
      if (key == LogicalKeyboardKey.escape ||
          key == LogicalKeyboardKey.backspace ||
          key == LogicalKeyboardKey.goBack) {
        Navigator.of(context).maybePop();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // 2. WHEN OSD IS HIDDEN:
    if (!_showOsd) {
      // Live TV: Up / Down arrows trigger Channel Zapping directly without showing overlay
      if (widget.isLive && _channelList != null && _channelList!.isNotEmpty) {
        if (key == LogicalKeyboardKey.arrowUp) {
          _zapChannel(-1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowDown) {
          _zapChannel(1);
          return KeyEventResult.handled;
        }
      } else {
        // VOD / Movies: Up or Down summons OSD and focuses Play button
        if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
          _showOsdControls();
          return KeyEventResult.handled;
        }
      }

      // VOD Direct Remote Seek on Left / Right
      if (!widget.isLive) {
        if (key == LogicalKeyboardKey.arrowLeft) {
          _seekBy(-10);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowRight) {
          _seekBy(30);
          return KeyEventResult.handled;
        }
      }

      // OK / Select / Enter / Space: Toggle Play / Pause directly
      if (key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.gameButtonA ||
          key == LogicalKeyboardKey.space) {
        _player.playOrPause();
        _startOsdTimeout();
        return KeyEventResult.handled;
      }

      // Remote Back / Escape when OSD is hidden -> Exit player
      if (key == LogicalKeyboardKey.escape ||
          key == LogicalKeyboardKey.backspace ||
          key == LogicalKeyboardKey.goBack) {
        Navigator.of(context).maybePop();
        return KeyEventResult.handled;
      }

      return KeyEventResult.ignored;
    }

    // 3. WHEN OSD IS VISIBLE:
    // Back / Escape dismisses the OSD and returns focus to root player
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.goBack) {
      _hideOsdControls();
      return KeyEventResult.handled;
    }

    // Reset OSD timer on any user D-Pad action while OSD is visible
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter) {
      _startOsdTimeout();
    }

    // Return ignored so Flutter's FocusScope naturally moves focus between
    // buttons (TvFocusable) on the HUD, and Enter/Select activates the focused button.
    return KeyEventResult.ignored;
  }

  Widget _buildFullScreenOverlay({
    required double maxWidth,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String message,
    required String secondaryLabel,
    required IconData secondaryIcon,
    required VoidCallback onSecondaryPressed,
  }) {
    final hasRescue = _resolvedTmdbId != null;
    return Container(
      color: Colors.black87,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 64, color: iconColor),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 24),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    if (hasRescue)
                      TvFocusable(
                        focusNode: _overlayPrimaryFocusNode,
                        onPressed: _rescueToWebPlayer,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.open_in_browser, color: Colors.white, size: 20),
                              SizedBox(width: 8),
                              Text(
                                'Watch in Web Player (Rescue)',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                        ),
                      ),
                    TvFocusable(
                      focusNode: hasRescue ? null : _overlayPrimaryFocusNode,
                      onPressed: onSecondaryPressed,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(secondaryIcon, color: Colors.white, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              secondaryLabel,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                    TvFocusable(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.arrow_back, color: Colors.white, size: 20),
                            SizedBox(width: 8),
                            Text('Back to Guide', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _hasFatalError || _isShortMediaWarningActive || !_showOsd,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _showOsd && !_hasFatalError && !_isShortMediaWarningActive) {
          _hideOsdControls();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _rootPlayerFocusNode,
          autofocus: true,
          onKeyEvent: _handlePlayerKey,
          child: GestureDetector(
            onTap: _toggleOsd,
            behavior: HitTestBehavior.opaque,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Hardware Accelerated Video
                Video(
                  controller: _videoController,
                  controls: NoVideoControls,
                  subtitleViewConfiguration: SubtitleViewConfiguration(
                    style: TextStyle(
                      height: 1.4,
                      fontSize: _subtitleFontSize,
                      letterSpacing: 0.0,
                      wordSpacing: 0.0,
                      color: const Color(0xffffffff),
                      fontWeight: FontWeight.normal,
                      backgroundColor: const Color(0xaa000000),
                    ),
                  ),
                ),

                // Pre-roll Visual Veiling
                if (_isPreRollVeiled && !_hasFatalError && !_isShortMediaWarningActive)
                  Container(
                    color: AppColors.background,
                    child: const Center(
                      child: CircularProgressIndicator(color: AppColors.primary),
                    ),
                  ),

                // Buffering Spinner
                if (_isBuffering && !_hasFatalError && !_isShortMediaWarningActive && !_isPreRollVeiled)
                  const Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),

                // Auto-Recovery Status Banner (during transient drops)
                if (_statusBannerMessage.isNotEmpty && !_hasFatalError && !_isShortMediaWarningActive)
                  Positioned(
                      top: 80,
                      left: 40,
                      right: 40,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.warning),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.warning),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  _statusBannerMessage,
                                  style: const TextStyle(color: AppColors.warning, fontSize: 13, fontWeight: FontWeight.bold),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // Fatal Recovery Modal Overlay
                  if (_hasFatalError)
                    _buildFullScreenOverlay(
                      maxWidth: 480,
                      icon: Icons.cloud_off,
                      iconColor: AppColors.error,
                      title: 'Stream Connection Dropped',
                      message: _statusBannerMessage,
                      secondaryLabel: 'Retry Stream',
                      secondaryIcon: Icons.refresh,
                      onSecondaryPressed: _manualRetry,
                    ),

                  // Short Media Watchdog Modal Overlay
                  if (_isShortMediaWarningActive && !_hasFatalError)
                    _buildFullScreenOverlay(
                      maxWidth: 520,
                      icon: Icons.movie_filter_outlined,
                      iconColor: AppColors.warning,
                      title: 'Short Video Detected',
                      message: _statusBannerMessage,
                      secondaryLabel: 'Play Stream Anyway',
                      secondaryIcon: Icons.play_arrow,
                      onSecondaryPressed: _playAnywayOverride,
                    ),

                  // On-Screen Display (OSD) Overlay
                  AnimatedOpacity(
                    opacity: (_showOsd && !_hasFatalError && !_isShortMediaWarningActive) ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 250),
                    child: FocusScope(
                      canRequestFocus: _showOsd && !_hasFatalError && !_isShortMediaWarningActive,
                      child: IgnorePointer(
                        ignoring: !_showOsd || _hasFatalError || _isShortMediaWarningActive,
                        child: Stack(
                        children: [
                          // Top Gradient Bar
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Colors.black87, Colors.transparent],
                                ),
                              ),
                              child: Row(
                                children: [
                                  TvBackButton(
                                    onPressed: () => Navigator.of(context).pop(),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _activeTitle,
                                          style: const TextStyle(
                                            color: AppColors.textPrimary,
                                            fontSize: 20,
                                            fontWeight: FontWeight.bold,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          (widget.season != null && widget.episode != null)
                                              ? 'Season ${widget.season} • Episode ${widget.episode}${widget.episodeTitle != null ? ' - ${widget.episodeTitle}' : ''}'
                                              : _activeCategoryName,
                                          style: const TextStyle(
                                            color: AppColors.textSecondary,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (widget.isLive)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: AppColors.secondary,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'LIVE',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),

                          // Bottom Gradient Controls Bar
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [Colors.black87, Colors.transparent],
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Seek Bar (for VOD)
                                  if (!widget.isLive && _duration > Duration.zero) ...[
                                    ListenableBuilder(
                                      listenable: Listenable.merge([_positionNotifier, _sliderDragMsNotifier]),
                                      builder: (context, _) {
                                        final position = _positionNotifier.value;
                                        final maxMs = _duration.inMilliseconds.toDouble();
                                        final displayedMs =
                                            (_sliderDragMsNotifier.value ?? position.inMilliseconds.toDouble())
                                                .clamp(0.0, maxMs);
                                        return Row(
                                          children: [
                                            Text(
                                              _formatDuration(Duration(milliseconds: displayedMs.toInt())),
                                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                                            ),
                                            Expanded(
                                              child: ExcludeFocus(
                                                child: Slider(
                                                  value: displayedMs,
                                                  max: maxMs,
                                                  activeColor: AppColors.primary,
                                                  inactiveColor: Colors.white24,
                                                  onChangeStart: (val) {
                                                    _osdTimer?.cancel();
                                                    _sliderDragMsNotifier.value = val;
                                                  },
                                                  onChanged: (val) {
                                                    _sliderDragMsNotifier.value = val;
                                                  },
                                                  onChangeEnd: (val) {
                                                    _pendingResumeSeconds = null;
                                                    final target = Duration(milliseconds: val.toInt());
                                                    _positionNotifier.value = target;
                                                    _sliderDragMsNotifier.value = null;
                                                    _player.seek(target);
                                                    _startOsdTimeout();
                                                  },
                                                ),
                                              ),
                                            ),
                                            Text(
                                              _formatDuration(_duration),
                                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 8),
                                  ],

                                  // Action Controls Row
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        if (!widget.isLive)
                                          TvFocusable(
                                            onPressed: () => _seekBy(-10),
                                            child: const Padding(
                                              padding: EdgeInsets.all(12),
                                              child: Icon(Icons.replay_10, color: Colors.white, size: 28),
                                            ),
                                          ),
                                        const SizedBox(width: 16),
                                        TvFocusable(
                                          focusNode: _playButtonFocusNode,
                                          autofocus: false,
                                          onPressed: () {
                                            _player.playOrPause();
                                            _startOsdTimeout();
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Icon(
                                              _isPlaying ? Icons.pause : Icons.play_arrow,
                                              color: Colors.white,
                                              size: 32,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 16),
                                        if (!widget.isLive)
                                          TvFocusable(
                                            onPressed: () => _seekBy(30),
                                            child: const Padding(
                                              padding: EdgeInsets.all(12),
                                              child: Icon(Icons.forward_30, color: Colors.white, size: 28),
                                            ),
                                          ),
                                        const SizedBox(width: 32),

                                        // Audio Track Picker
                                        TvFocusable(
                                          onPressed: _showAudioTrackSelector,
                                          child: const Padding(
                                            padding: EdgeInsets.all(12),
                                            child: Icon(Icons.audiotrack, color: Colors.white, size: 26),
                                          ),
                                        ),
                                        const SizedBox(width: 12),

                                        // Subtitle Picker
                                        TvFocusable(
                                          onPressed: _showSubtitleSelector,
                                          child: const Padding(
                                            padding: EdgeInsets.all(12),
                                            child: Icon(Icons.subtitles, color: Colors.white, size: 26),
                                          ),
                                        ),

                                        // Server Switcher (Visible for VOD or when multiple sources exist)
                                        if (_availableSources.length > 1 || (!widget.isLive && _resolvedTmdbId != null)) ...[
                                          const SizedBox(width: 12),
                                          TvFocusable(
                                            onPressed: _showServerSelector,
                                            child: const Padding(
                                              padding: EdgeInsets.all(12),
                                              child: Icon(Icons.dns_rounded, color: Colors.white, size: 26),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
