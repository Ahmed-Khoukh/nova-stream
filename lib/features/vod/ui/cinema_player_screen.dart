import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/tv_focusable.dart';
import '../../player/logic/player_stream_helpers.dart';
import '../data/sources/stream_provider_config.dart';

/// 10-foot TV and mobile Cinema Player for TMDB Movies & Series.
/// Supports both native D-Pad remote control and full mouse/touch pointer interaction.
class CinemaPlayerScreen extends StatefulWidget {
  final int tmdbId;
  final String title;
  final bool isTv;
  final int? season;
  final int? episode;
  final String? episodeTitle;

  const CinemaPlayerScreen({
    super.key,
    required this.tmdbId,
    required this.title,
    this.isTv = false,
    this.season,
    this.episode,
    this.episodeTitle,
  });

  /// Whitelist of verified embed streaming hosts permitted for top-level navigation.
  static const List<String> allowedHosts = [
    'vidlink.pro',
    'multiembed.mov',
    'streamingnow.mov',
    'multiembed.stream',
    'anyembed.xyz',
    'embed.su',
    'autoembed.cc',
    'superembed.stream',
    '2vcdn.skin',
  ];

  /// Validates whether a URL belongs to an approved streaming host or direct HTTP(S) media stream.
  static bool isHostAllowed(String rawUrl) {
    final trimmed = rawUrl.trim().toLowerCase();
    if (trimmed == 'about:blank') return true;

    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }

    final host = uri.host.toLowerCase();
    final isProviderHost = allowedHosts.any((allowed) => host == allowed || host.endsWith('.$allowed'));
    final path = uri.path.toLowerCase();
    final isStreamingMedia = path.endsWith('.m3u8') || path.endsWith('.mp4');

    return isProviderHost || isStreamingMedia;
  }

  @override
  State<CinemaPlayerScreen> createState() => _CinemaPlayerScreenState();
}

class _CinemaPlayerScreenState extends State<CinemaPlayerScreen> {
  late final List<StreamProviderConfig> _providers;
  int _currentProviderIndex = 0;

  WebViewController? _webViewController;
  bool _isLoading = true;
  bool _showOsd = true;
  Timer? _osdTimer;
  final FocusNode _remoteFocusNode = FocusNode(debugLabel: 'CinemaRootFocus');
  final FocusNode _playButtonFocusNode = FocusNode(debugLabel: 'CinemaPlayButtonFocus');
  int _syntheticPointerId = 1;

  @override
  void initState() {
    super.initState();
    _providers = StreamProviderConfig.defaultProviders;
    unawaited(setKeepScreenOn(true));
    _initWebViewController();
    _startOsdTimeout();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _showOsd) {
        _playButtonFocusNode.requestFocus();
      }
    });
  }

  void _initWebViewController() {
    try {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.black)
        ..setUserAgent(
          'Mozilla/5.0 (Linux; Android 13; Android TV) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) {
              final url = request.url.toLowerCase();

              // 1. Guard against top-level main frame hijacks (e.g. ad scripts redirecting to google.com or vastlyra.com)
              if (request.isMainFrame) {
                if (!CinemaPlayerScreen.isHostAllowed(request.url)) {
                  debugPrint('[CinemaPlayer] Blocked top-level hijack attempt to external domain: ${request.url}');
                  return NavigationDecision.prevent;
                }
              }

              // 2. Block anti-bot trackers, ad engines, popunders, and scam domains across all frames
              if (url.contains('vastlyra') ||
                  url.contains('google.com') ||
                  url.contains('adsco.re') ||
                  url.contains(':2087') ||
                  url.contains('doubleclick') ||
                  url.contains('googleads') ||
                  url.contains('popads') ||
                  url.contains('onclick') ||
                  url.contains('adplox') ||
                  url.contains('tagivi') ||
                  url.contains('survey-twist') ||
                  url.contains('histats') ||
                  url.contains('1xbet') ||
                  url.contains('bet365') ||
                  url.contains('casino')) {
                debugPrint('[CinemaPlayer] Blocked ad/tracker navigation: ${request.url}');
                return NavigationDecision.prevent;
              }

              debugPrint('[CinemaPlayer] Allowed navigation: ${request.url}');
              return NavigationDecision.navigate;
            },
            onPageStarted: (url) {
              debugPrint('[CinemaPlayer] Page started loading: $url');
              if (mounted) setState(() => _isLoading = true);
            },
            onPageFinished: (url) {
              debugPrint('[CinemaPlayer] Page finished loading: $url');
              if (mounted) {
                setState(() => _isLoading = false);
                _injectPlayerEnhancements();
              }
            },
            onWebResourceError: (error) {
              debugPrint('[CinemaPlayer] Web resource error (${error.errorCode}): ${error.description} on ${error.url}');
            },
          ),
        );

      // Enable media autoplay without user touch interaction on Android TV/mobile
      if (controller.platform is AndroidWebViewController) {
        final androidController = controller.platform as AndroidWebViewController;
        androidController.setMediaPlaybackRequiresUserGesture(false);
      }

      _webViewController = controller;
      _loadCurrentProvider();
    } catch (e) {
      debugPrint('[CinemaPlayer] WebViewController unavailable: $e');
    }
  }

  void _loadCurrentProvider() {
    if (_currentProviderIndex >= _providers.length) return;
    final provider = _providers[_currentProviderIndex];

    final targetUrl = _buildTargetUrl(provider);
    debugPrint('[CinemaPlayer] Loading provider [$_currentProviderIndex]: "${provider.name}" URL: $targetUrl');
    try {
      final requestHeaders = Map<String, String>.from(provider.defaultHeaders)
        ..removeWhere((k, _) => k.toLowerCase() == 'user-agent');
      _webViewController?.loadRequest(
        Uri.parse(targetUrl),
        headers: requestHeaders,
      );
    } catch (e) {
      debugPrint('[CinemaPlayer] Error loading request: $e');
    }

    _showOsdControls();
  }

  String _buildTargetUrl(StreamProviderConfig provider) {
    final baseUrl = (widget.isTv && widget.season != null && widget.episode != null)
        ? provider.buildTvUrl(widget.tmdbId, widget.season!, widget.episode!)
        : provider.buildMovieUrl(widget.tmdbId);
    return provider.id == 'vidlink'
        ? '$baseUrl?autoplay=true&primaryColor=6366F1'
        : baseUrl;
  }

  void _injectPlayerEnhancements() {
    const js = r'''
      (function() {
        // 1. Suppress popups, alerts, and new tabs
        window.open = function() { return null; };
        window.alert = function() {};
        window.confirm = function() { return true; };
        window.prompt = function() { return null; };
        window.onbeforeunload = null;

        // 2. Black background & remove blocking ad/captcha overlays
        var style = document.getElementById('nova-cinema-style');
        if (!style) {
          style = document.createElement('style');
          style.id = 'nova-cinema-style';
          style.innerHTML = 'body, html { margin:0!important; padding:0!important; overflow:hidden!important; background:#000!important; } ' +
            '.ad-container, [id*="banner"], [class*="banner"], iframe[src*="ad"], ' +
            '.modal-backdrop, .ad-close, .close-ad, .pop-close, [class*="turnstile"], [class*="robot" i], [id*="robot" i], [class*="captcha" i] { display:none!important; pointer-events:none!important; }';
          document.head.appendChild(style);
        }

        // 3. Cross-frame recursive scanner & autoplay assistant
        function autoEnhance(doc) {
          if (!doc) return;

          // Auto-activate MultiEmbed welcome play form if present
          var welcomeForm = doc.getElementById('welcome-play-form');
          if (welcomeForm) {
            var pBtn = doc.querySelector('.play-button') || doc.getElementById('play') || doc.querySelector('.form-button-click');
            if (pBtn) {
              try { pBtn.click(); } catch(e){}
            }
          }

          // Try starting native HTML5 video directly if paused (does not trigger ad click handlers)
          var videos = doc.querySelectorAll('video');
          for (var k = 0; k < videos.length; k++) {
            var v = videos[k];
            if (v.paused) {
              try { v.play().catch(function(){}); } catch(e){}
            }
          }

          // Recursively inspect accessible iframes
          var iframes = doc.querySelectorAll('iframe');
          for (var m = 0; m < iframes.length; m++) {
            try {
              var ifrDoc = iframes[m].contentDocument || iframes[m].contentWindow.document;
              if (ifrDoc) autoEnhance(ifrDoc);
            } catch(e){}
          }
        }

        // Run enhance once on load and once after a short delay (never in a continuous loop to prevent bot triggers)
        autoEnhance(document);
        setTimeout(function() { autoEnhance(document); }, 1500);
      })();
    ''';

    try {
      _webViewController?.runJavaScript(js);
    } catch (_) {}
  }

  void _startOsdTimeout() {
    _osdTimer?.cancel();
    _osdTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showOsd) {
        _hideOsdControls();
      }
    });
  }

  void _showOsdControls() {
    if (!mounted) return;
    setState(() => _showOsd = true);
    _startOsdTimeout();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _showOsd) {
        _playButtonFocusNode.requestFocus();
      }
    });
  }

  void _hideOsdControls() {
    if (!mounted || !_showOsd) return;
    setState(() => _showOsd = false);
    _osdTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _remoteFocusNode.requestFocus();
      }
    });
  }

  /// Dispatches a synthetic hardware touch event down into the Android/iOS PlatformView.
  /// Bypasses browser iframe cross-origin boundaries to click play buttons & controls.
  void _dispatchHardwareTapAt(Offset position) {
    if (!mounted) return;
    final pointer = _syntheticPointerId++;

    GestureBinding.instance.handlePointerEvent(
      PointerDownEvent(
        pointer: pointer,
        position: position,
        kind: PointerDeviceKind.touch,
      ),
    );
    Future.delayed(const Duration(milliseconds: 60), () {
      GestureBinding.instance.handlePointerEvent(
        PointerUpEvent(
          pointer: pointer,
          position: position,
          kind: PointerDeviceKind.touch,
        ),
      );
    });
  }

  /// Dispatches a hardware tap at the exact screen center where video play icons reside.
  void _dispatchHardwareCenterTap() {
    if (!mounted) return;
    final size = MediaQuery.sizeOf(context);
    final center = Offset(size.width / 2, size.height / 2);
    _dispatchHardwareTapAt(center);
  }

  Future<void> _togglePlayPause() async {
    _showOsdControls();

    // Try HTML5 DOM video control first; only fall back to synthetic OS center tap if JS
    // could not find/toggle a same-origin player (avoids double-toggling <video> on VidLink).
    const js = r'''
      (function() {
        function toggleInDoc(doc) {
          if (!doc) return false;
          var v = doc.querySelector('video');
          if (v) {
            if (v.paused) v.play().catch(function(){}); else v.pause();
            return true;
          }
          var playBtn = doc.querySelector('.play-btn, #play, .vjs-big-play-button, button.play, .jw-display-icon-container, [aria-label="Play"], [aria-label="Pause"], .playbtnx, .playicon, .play-button');
          if (playBtn) {
            playBtn.click();
            return true;
          }
          var welcomeForm = doc.getElementById('welcome-play-form');
          if (welcomeForm) {
            var pBtn = doc.querySelector('.play-button') || doc.getElementById('play');
            if (pBtn) {
              pBtn.click();
              return true;
            }
          }
          var iframes = doc.querySelectorAll('iframe');
          for (var i = 0; i < iframes.length; i++) {
            try {
              var fDoc = iframes[i].contentDocument || iframes[i].contentWindow.document;
              if (fDoc && toggleInDoc(fDoc)) return true;
            } catch(e) {}
            try {
              iframes[i].contentWindow.postMessage('{"event":"command","func":"playVideo","args":""}', '*');
              iframes[i].contentWindow.postMessage('{"method":"play"}', '*');
            } catch(e) {}
          }
          return false;
        }
        return toggleInDoc(document);
      })();
    ''';
    bool handledByJs = false;
    try {
      final res = await _webViewController?.runJavaScriptReturningResult(js);
      handledByJs = res == true || res?.toString() == 'true';
    } catch (_) {}

    if (!handledByJs && mounted) {
      _dispatchHardwareCenterTap();
    }
  }

  void _seekBy(int seconds) {
    final js = '''
      (function() {
        function seekInDoc(doc) {
          if (!doc) return false;
          var v = doc.querySelector('video');
          if (v) {
            v.currentTime = Math.max(0, v.currentTime + ($seconds));
            return true;
          }
          var iframes = doc.querySelectorAll('iframe');
          for (var i = 0; i < iframes.length; i++) {
            try {
              var fDoc = iframes[i].contentDocument || iframes[i].contentWindow.document;
              if (fDoc && seekInDoc(fDoc)) return true;
            } catch(e) {}
          }
          return false;
        }

        var handled = seekInDoc(document);
        if (!handled) {
          var key = ${seconds > 0 ? "'ArrowRight'" : "'ArrowLeft'"};
          var code = ${seconds > 0 ? 39 : 37};
          var evt = new KeyboardEvent('keydown', {key: key, code: key, keyCode: code, which: code, bubbles: true});
          document.dispatchEvent(evt);
          if (document.activeElement) document.activeElement.dispatchEvent(evt);
        }
      })();
    ''';
    _webViewController?.runJavaScript(js).catchError((_) {});
    _showOsdControls();
  }

  void _skipAd() {
    // 1. Dispatch real OS pointer tap at typical skip ad button position (lower-right corner: 85% width, 82% height)
    final size = MediaQuery.sizeOf(context);
    final skipPos = Offset(size.width * 0.85, size.height * 0.82);
    _dispatchHardwareTapAt(skipPos);

    // 2. Also scan DOM recursively for any skip buttons
    const js = r'''
      (function() {
        function skipInDoc(doc) {
          if (!doc) return false;
          var found = false;
          var elements = doc.querySelectorAll('button, a, div, span, [class*="skip" i], [id*="skip" i]');
          for (var i = 0; i < elements.length; i++) {
            var el = elements[i];
            var t = (el.innerText || el.textContent || '').trim().toLowerCase();
            if (t.includes('skip') || t.includes('تخطي') || el.className.toLowerCase().includes('skip')) {
              try { el.click(); found = true; } catch(e){}
            }
          }
          var closeElements = doc.querySelectorAll('.ad-close, .close-ad, .pop-close, [aria-label="Close"], [aria-label="close"]');
          for (var j = 0; j < closeElements.length; j++) {
            try { closeElements[j].click(); found = true; } catch(e){}
          }
          var iframes = doc.querySelectorAll('iframe');
          for (var k = 0; k < iframes.length; k++) {
            try {
              var fDoc = iframes[k].contentDocument || iframes[k].contentWindow.document;
              if (fDoc && skipInDoc(fDoc)) found = true;
            } catch(e){}
          }
          return found;
        }
        skipInDoc(document);
      })();
    ''';
    _webViewController?.runJavaScript(js).catchError((_) {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Skipping Ads / Overlays...'),
        duration: Duration(seconds: 1),
        backgroundColor: AppColors.surfaceHighlight,
      ),
    );
    _showOsdControls();
  }

  void _switchServer(int index) {
    if (index >= 0 && index < _providers.length) {
      setState(() {
        _currentProviderIndex = index;
        _isLoading = true;
      });
      _loadCurrentProvider();
    }
  }

  KeyEventResult _handleRemoteKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final key = event.logicalKey;

    // 1. Dedicated physical media keys (always perform direct action)
    if (key == LogicalKeyboardKey.mediaPlayPause) {
      _togglePlayPause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaRewind) {
      _seekBy(-10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward || key == LogicalKeyboardKey.pageDown) {
      _skipAd();
      return KeyEventResult.handled;
    }

    // 2. WHEN OSD IS HIDDEN (State 1: Direct Playback Remote)
    if (!_showOsd) {
      if (key == LogicalKeyboardKey.arrowLeft) {
        _seekBy(-10);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowRight) {
        _seekBy(10);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
        _showOsdControls();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.gameButtonA ||
          key == LogicalKeyboardKey.space) {
        _togglePlayPause();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape ||
          key == LogicalKeyboardKey.backspace ||
          key == LogicalKeyboardKey.goBack) {
        Navigator.of(context).maybePop();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // 3. WHEN OSD IS VISIBLE (State 2: Menu / HUD Navigation)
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

    // Return ignored so Flutter's FocusScope naturally traverses HUD buttons and server chips!
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _osdTimer?.cancel();
    _remoteFocusNode.dispose();
    _playButtonFocusNode.dispose();
    try {
      final controller = _webViewController;
      if (controller != null) {
        unawaited(controller.clearCache().catchError((_) {}));
        unawaited(controller.loadRequest(Uri.parse('about:blank')).catchError((_) {}));
      }
    } catch (_) {}
    unawaited(setKeepScreenOn(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentProvider = _providers[_currentProviderIndex];
    final mediaSubtitle = widget.isTv && widget.season != null && widget.episode != null
        ? 'Season ${widget.season} • Episode ${widget.episode}${widget.episodeTitle != null ? ' - ${widget.episodeTitle}' : ''}'
        : 'Feature Film';

    return PopScope(
      canPop: !_showOsd,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _showOsd) {
          _hideOsdControls();
        }
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _remoteFocusNode,
        autofocus: true,
        onKeyEvent: _handleRemoteKey,
        child: Stack(
          children: [
            // 1. Cinema Video Player (WebView) with EagerGestureRecognizer so mouse and touch pass through
            if (_webViewController != null)
              Positioned.fill(
                child: WebViewWidget(
                  controller: _webViewController!,
                  gestureRecognizers: {
                    Factory<OneSequenceGestureRecognizer>(
                      () => EagerGestureRecognizer(),
                    ),
                  },
                ),
              )
            else
              const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),

            // 2. Loading Spinner
            if (_isLoading)
              IgnorePointer(
                child: Container(
                  color: Colors.black54,
                  child: const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: AppColors.primary),
                        SizedBox(height: 16),
                        Text(
                          'Loading cinema stream...',
                          style: TextStyle(color: Colors.white, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // 3. Top OSD Bar (Positioned only at the top - NEVER blocks the center video)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Focus(
                canRequestFocus: false,
                descendantsAreFocusable: _showOsd,
                child: AnimatedOpacity(
                  opacity: _showOsd ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 250),
                  child: IgnorePointer(
                    ignoring: !_showOsd,
                  child: Container(
                    padding: const EdgeInsets.only(top: 8, bottom: 16, left: 16, right: 16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.black.withValues(alpha: 0.9),
                          Colors.transparent,
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Row(
                        children: [
                          TvBackButton(onPressed: () => Navigator.of(context).pop()),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  mediaSubtitle,
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.primary),
                            ),
                            child: Text(
                              currentProvider.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              ),
            ),

            // 4. Bottom OSD Bar (Positioned only at the bottom - leaves center 100% clickable)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Focus(
                canRequestFocus: false,
                descendantsAreFocusable: _showOsd,
                child: AnimatedOpacity(
                  opacity: _showOsd ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 250),
                  child: IgnorePointer(
                    ignoring: !_showOsd,
                  child: Container(
                    padding: const EdgeInsets.only(top: 16, bottom: 8, left: 16, right: 16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.9),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Server Switcher Row
                          SizedBox(
                            height: 38,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _providers.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 8),
                              itemBuilder: (context, idx) {
                                final isSelected = idx == _currentProviderIndex;
                                final p = _providers[idx];
                                return TvFocusable(
                                  onPressed: () => _switchServer(idx),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: isSelected ? AppColors.primary : AppColors.surfaceHighlight,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isSelected ? Colors.white : Colors.white12,
                                      ),
                                    ),
                                    child: Text(
                                      p.name,
                                      style: TextStyle(
                                        color: isSelected ? Colors.white : AppColors.textSecondary,
                                        fontSize: 12,
                                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 10),

                          // Quick Playback Controls
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _buildHudButton(
                                  icon: Icons.replay_10_rounded,
                                  label: '-10s',
                                  onPressed: () => _seekBy(-10),
                                ),
                                const SizedBox(width: 12),
                                _buildHudButton(
                                  focusNode: _playButtonFocusNode,
                                  icon: Icons.play_arrow_rounded,
                                  label: 'Play/Pause',
                                  isPrimary: true,
                                  onPressed: _togglePlayPause,
                                ),
                                const SizedBox(width: 12),
                                _buildHudButton(
                                  icon: Icons.forward_10_rounded,
                                  label: '+10s',
                                  onPressed: () => _seekBy(10),
                                ),
                                const SizedBox(width: 12),
                                _buildHudButton(
                                  icon: Icons.skip_next_rounded,
                                  label: 'Skip Ad',
                                  onPressed: _skipAd,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
              ),

            // 5. Floating OSD Toggle Button (Small corner icon when OSD is hidden)
            if (!_showOsd)
              Positioned(
                top: 16,
                right: 16,
                child: SafeArea(
                  child: TvFocusable(
                    onPressed: _showOsdControls,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white24),
                      ),
                      child: const Icon(Icons.tune_rounded, color: Colors.white, size: 20),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _buildHudButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool isPrimary = false,
    FocusNode? focusNode,
  }) {
    return TvFocusable(
      focusNode: focusNode,
      onPressed: onPressed,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: isPrimary ? 16 : 12, vertical: 7),
        decoration: BoxDecoration(
          color: isPrimary ? AppColors.primary : AppColors.surfaceHighlight.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: isPrimary ? AppColors.primary : Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: Colors.white),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
