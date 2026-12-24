import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../core/di/service_locator.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/app_update_dialog.dart';
import '../core/widgets/tv_focusable.dart';
import '../features/onboarding/domain/models/playlist_source.dart';
import '../features/onboarding/logic/auth_cubit.dart';
import '../features/onboarding/logic/auth_state.dart';

/// Exposes whether the current screen is hosted inside the wide 10-foot TV shell.
class TvShellScope extends InheritedWidget {
  final bool isActive;

  const TvShellScope({
    super.key,
    required this.isActive,
    required super.child,
  });

  static bool isActiveOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<TvShellScope>()?.isActive ?? false;
  }

  @override
  bool updateShouldNotify(TvShellScope oldWidget) => isActive != oldWidget.isActive;
}

/// Persistent collapsible left navigation rail on TV/wide viewports (>= 840dp).
/// Keeps the existing mobile hub-and-spoke layout untouched on smaller screens.
class TvNavigationShell extends StatefulWidget {
  final String location;
  final Widget child;

  const TvNavigationShell({
    super.key,
    required this.location,
    required this.child,
  });

  @override
  State<TvNavigationShell> createState() => _TvNavigationShellState();
}

class _TvNavigationShellState extends State<TvNavigationShell> {
  static const double _tvBreakpoint = 840.0;
  static const double _collapsedWidth = 76.0;
  bool _railExpanded = false;
  int _navNonce = 0;
  bool _hasCheckedUpdate = false;

  final FocusScopeNode _railScopeNode = FocusScopeNode(debugLabel: 'TvNavRail');
  final FocusNode _contentFocusNode = FocusNode(
    debugLabel: 'TvNavContent',
    skipTraversal: true,
  );
  final Map<String, FocusNode> _railItemNodes = {
    'home': FocusNode(debugLabel: 'TvNav_home'),
    'live': FocusNode(debugLabel: 'TvNav_live'),
    'movies': FocusNode(debugLabel: 'TvNav_movies'),
    'series': FocusNode(debugLabel: 'TvNav_series'),
    'free': FocusNode(debugLabel: 'TvNav_free'),
    'updates': FocusNode(debugLabel: 'TvNav_updates'),
    'playlist': FocusNode(debugLabel: 'TvNav_playlist'),
  };
  FocusNode? _lastContentFocusNode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdateSilently());
  }

  Future<void> _checkUpdateSilently() async {
    if (_hasCheckedUpdate || !mounted) return;
    _hasCheckedUpdate = true;
    final update = await ServiceLocator.instance.appUpdateService.checkForUpdate(silent: true);
    if (update != null && mounted) {
      await showAppUpdateDialog(context, update);
    }
  }

  @override
  void dispose() {
    _railScopeNode.dispose();
    _contentFocusNode.dispose();
    for (final node in _railItemNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  String _activeRailKey(String path, String? tabParam) {
    if (path == '/dashboard') return 'home';
    if (path == '/live') return 'live';
    if (tabParam == 'series') return 'series';
    if (tabParam == 'free') return 'free';
    return 'movies';
  }

  KeyEventResult _handleContentKeyEvent(
    FocusNode node,
    KeyEvent event,
    String activeKey,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    final primary = FocusManager.instance.primaryFocus;
    final editable = primary?.context?.findAncestorWidgetOfExactType<EditableText>();
    if (editable != null && !editable.readOnly) {
      return KeyEventResult.ignored;
    }
    final moved = primary?.focusInDirection(TraversalDirection.left) ?? false;
    if (moved) return KeyEventResult.handled;

    _lastContentFocusNode = primary;
    final targetNode = _railItemNodes[activeKey];
    if (targetNode != null && targetNode.context != null && targetNode.canRequestFocus) {
      targetNode.requestFocus();
    } else {
      _railScopeNode.requestFocus();
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _handleRailKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    _focusContent();
    return KeyEventResult.handled;
  }

  void _focusContent() {
    final last = _lastContentFocusNode;
    if (last != null && last.context != null && last.canRequestFocus) {
      last.requestFocus();
      return;
    }
    for (final descendant in _contentFocusNode.descendants) {
      if (descendant.canRequestFocus && !descendant.skipTraversal) {
        descendant.requestFocus();
        return;
      }
    }
  }

  void _navigateFromRail(String target) {
    context.go(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _lastContentFocusNode = null;
        _focusContent();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isTv = MediaQuery.sizeOf(context).width >= _tvBreakpoint;
    if (!isTv) {
      return TvShellScope(isActive: false, child: widget.child);
    }

    final authCubit = AuthCubit.maybeOf(context);
    if (authCubit == null) {
      return _buildShell(context, AuthCubit.activeSessionOf(context));
    }
    return BlocBuilder<AuthCubit, AuthState>(
      bloc: authCubit,
      builder: (context, _) => _buildShell(context, authCubit.currentSource),
    );
  }

  Widget _buildShell(BuildContext context, PlaylistSource? activeSource) {
    final isCustomPlaylist =
        activeSource != null && activeSource.type != PlaylistType.freeDemo;

    final uri = Uri.tryParse(widget.location);
    final path = uri?.path ?? '/dashboard';
    final tabParam = uri?.queryParameters['tab'];
    final isDashboard = path == '/dashboard';
    final isLive = path == '/live';
    final isFreeCinema = path == '/movies' && tabParam == 'free';
    final isSeries = path == '/movies' && tabParam == 'series';
    final isMovies = path == '/movies' && !isSeries && !isFreeCinema;
    final activeKey = _activeRailKey(path, tabParam);

    return PopScope(
      canPop: isDashboard && !_railExpanded,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_railExpanded) {
          _focusContent();
          return;
        }
        if (isDashboard) return;
        final editable = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>();
        if (editable != null && !editable.readOnly) return;
        context.go('/dashboard');
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.only(left: _collapsedWidth),
                child: Focus(
                  focusNode: _contentFocusNode,
                  skipTraversal: true,
                  onKeyEvent: (node, event) =>
                      _handleContentKeyEvent(node, event, activeKey),
                  child: TvShellScope(
                    isActive: true,
                    child: widget.child,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: FocusScope(
                node: _railScopeNode,
                onFocusChange: (hasFocus) {
                  if (mounted && _railExpanded != hasFocus) {
                    setState(() => _railExpanded = hasFocus);
                  }
                },
                onKeyEvent: _handleRailKeyEvent,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  width: _railExpanded ? 204 : _collapsedWidth,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    border: const Border(right: BorderSide(color: Colors.white10)),
                    boxShadow: _railExpanded
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: 24,
                              offset: const Offset(6, 0),
                            ),
                          ]
                        : null,
                  ),
                  child: SafeArea(
                    right: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 20),
                      child: LayoutBuilder(
                        builder: (context, railConstraints) {
                          final showLabels = _railExpanded && railConstraints.maxWidth >= 140;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                child: Row(
                                  mainAxisAlignment: showLabels ? MainAxisAlignment.start : MainAxisAlignment.center,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.asset(
                                        'assets/icon/app_icon.png',
                                        width: 38,
                                        height: 38,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    if (showLabels) ...[
                                      const SizedBox(width: 10),
                                      const Expanded(
                                        child: Text(
                                          'NovaStream',
                                          style: TextStyle(
                                            color: AppColors.textPrimary,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.clip,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 20),
                              _RailNavItem(
                                focusNode: _railItemNodes['home'],
                                icon: Icons.home_rounded,
                                label: 'Home',
                                isActive: isDashboard,
                                expanded: showLabels,
                                onPressed: () => isDashboard
                                    ? _focusContent()
                                    : _navigateFromRail('/dashboard'),
                              ),
                              const SizedBox(height: 8),
                              _RailNavItem(
                                focusNode: _railItemNodes['live'],
                                icon: Icons.live_tv_rounded,
                                label: 'Live TV',
                                isActive: isLive,
                                expanded: showLabels,
                                onPressed: () => isLive
                                    ? _focusContent()
                                    : _navigateFromRail('/live'),
                              ),
                              const SizedBox(height: 8),
                              _RailNavItem(
                                focusNode: _railItemNodes['movies'],
                                icon: Icons.movie_rounded,
                                label: 'Movies',
                                isActive: isMovies,
                                expanded: showLabels,
                                onPressed: () => _navigateFromRail('/movies?tab=movies&n=${++_navNonce}'),
                              ),
                              const SizedBox(height: 8),
                              _RailNavItem(
                                focusNode: _railItemNodes['series'],
                                icon: Icons.tv_rounded,
                                label: 'Series',
                                isActive: isSeries,
                                expanded: showLabels,
                                onPressed: () => _navigateFromRail('/movies?tab=series&n=${++_navNonce}'),
                              ),
                              if (isCustomPlaylist) ...[
                                const SizedBox(height: 8),
                                _RailNavItem(
                                  focusNode: _railItemNodes['free'],
                                  icon: Icons.local_movies_rounded,
                                  label: 'Free Cinema',
                                  isActive: isFreeCinema,
                                  expanded: showLabels,
                                  onPressed: () => _navigateFromRail('/movies?tab=free&n=${++_navNonce}'),
                                ),
                              ],
                              const Spacer(),
                              _RailNavItem(
                                focusNode: _railItemNodes['updates'],
                                icon: Icons.system_update_rounded,
                                label: 'Updates',
                                isActive: false,
                                expanded: showLabels,
                                onPressed: () => checkAndShowUpdateDialog(context),
                              ),
                              const SizedBox(height: 8),
                              _RailNavItem(
                                focusNode: _railItemNodes['playlist'],
                                icon: Icons.swap_horiz_rounded,
                                label: 'Playlist',
                                isActive: false,
                                expanded: showLabels,
                                onPressed: () => context.push('/connect'),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RailNavItem extends StatelessWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final String label;
  final bool isActive;
  final bool expanded;
  final VoidCallback onPressed;

  const _RailNavItem({
    this.focusNode,
    required this.icon,
    required this.label,
    required this.isActive,
    required this.expanded,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      focusNode: focusNode,
      scaleFactor: 1.04,
      color: isActive ? AppColors.primary.withValues(alpha: 0.2) : Colors.transparent,
      focusedColor: AppColors.surfaceHighlight,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
      onPressed: onPressed,
      child: Row(
        mainAxisAlignment: expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 22,
            color: isActive ? AppColors.primary : AppColors.textSecondary,
          ),
          if (expanded) ...[
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: isActive ? AppColors.textPrimary : AppColors.textSecondary,
                  fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                  fontSize: 15,
                ),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
