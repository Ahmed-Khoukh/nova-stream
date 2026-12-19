import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';

class SecondaryActionIntent extends Intent {
  const SecondaryActionIntent();
}

/// TvFocusable wraps any card, tile, or button to provide 10-foot TV D-Pad focus.
/// Features:
/// - 1.06x smooth scale transformation on remote focus.
/// - Electric Indigo glowing border & elevated shadow.
/// - Automatic Enter/Select key activation.
class TvFocusable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onFocusChange;
  final bool autofocus;
  final BorderRadius? borderRadius;
  final double scaleFactor;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? focusedColor;
  final FocusNode? focusNode;

  const TvFocusable({
    super.key,
    required this.child,
    this.onPressed,
    this.onLongPress,
    this.onFocusChange,
    this.autofocus = false,
    this.borderRadius,
    this.scaleFactor = 1.06,
    this.padding,
    this.color,
    this.focusedColor,
    this.focusNode,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  late FocusNode _focusNode;
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _initFocusNode();
  }

  void _initFocusNode() {
    _focusNode = widget.focusNode ?? FocusNode();
    _focusNode.addListener(_handleFocusChanged);
  }

  @override
  void didUpdateWidget(TvFocusable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != oldWidget.focusNode) {
      _focusNode.removeListener(_handleFocusChanged);
      if (oldWidget.focusNode == null) {
        _focusNode.dispose();
      }
      _initFocusNode();
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChanged);
    if (widget.focusNode == null) {
      _focusNode.dispose();
    }
    super.dispose();
  }

  void _handleFocusChanged() {
    if (_isFocused != _focusNode.hasFocus) {
      setState(() {
        _isFocused = _focusNode.hasFocus;
      });
      widget.onFocusChange?.call(_isFocused);

      if (_isFocused && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _focusNode.hasFocus) {
            Scrollable.ensureVisible(
              context,
              alignment: 0.35,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
            );
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBorderRadius = widget.borderRadius ?? BorderRadius.circular(12);

    return FocusableActionDetector(
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.contextMenu): SecondaryActionIntent(),
        SingleActivator(LogicalKeyboardKey.keyF): SecondaryActionIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (intent) {
            widget.onPressed?.call();
            return null;
          },
        ),
        SecondaryActionIntent: CallbackAction<SecondaryActionIntent>(
          onInvoke: (intent) {
            widget.onLongPress?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        onTap: () {
          _focusNode.requestFocus();
          widget.onPressed?.call();
        },
        onLongPress: widget.onLongPress != null
            ? () {
                _focusNode.requestFocus();
                widget.onLongPress?.call();
              }
            : null,
        child: AnimatedScale(
          scale: _isFocused ? widget.scaleFactor : 1.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: widget.padding,
            decoration: BoxDecoration(
              borderRadius: effectiveBorderRadius,
              color: _isFocused
                  ? (widget.focusedColor ?? AppColors.surfaceHighlight)
                  : (widget.color ?? AppColors.surface),
              border: Border.all(
                color: _isFocused ? AppColors.primary : Colors.transparent,
                width: 2.5,
              ),
              boxShadow: _isFocused
                  ? [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.45),
                        blurRadius: 18,
                        spreadRadius: 2,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// TvBackButton provides a sleek, circular back navigation button
/// that adheres to 10-foot TV remote focus and modern mobile UI.
class TvBackButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const TvBackButton({super.key, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: SizedBox(
        width: 40,
        height: 40,
        child: TvFocusable(
          borderRadius: BorderRadius.circular(20),
          color: AppColors.surfaceHighlight.withValues(alpha: 0.6),
          onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
          child: const Center(
            child: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: AppColors.textPrimary,
              size: 18,
            ),
          ),
        ),
      ),
    );
  }
}

/// TvTextField wraps a TextField with TV remote D-Pad navigation.
/// Solves the standard Flutter Android TV issue where TextField traps
/// arrow navigation and does not respond to remote OK buttons.
class TvTextField extends StatefulWidget {
  final TextEditingController controller;
  final String? hintText;
  final String? labelText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;
  final FocusNode? focusNode;

  const TvTextField({
    super.key,
    required this.controller,
    this.hintText,
    this.labelText,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.textInputAction = TextInputAction.next,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
  });

  @override
  State<TvTextField> createState() => _TvTextFieldState();
}

class _TvTextFieldState extends State<TvTextField> {
  late FocusNode _focusNode;
  bool _isFocused = false;
  bool _isActivated = false;

  @override
  void initState() {
    super.initState();
    _initFocusNode();
  }

  void _initFocusNode() {
    _focusNode = widget.focusNode ?? FocusNode();
    _focusNode.onKeyEvent = _handleKeyEvent;
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(TvTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != oldWidget.focusNode) {
      _focusNode.removeListener(_onFocusChange);
      if (oldWidget.focusNode == null) {
        _focusNode.dispose();
      } else {
        _focusNode.onKeyEvent = null;
      }
      _initFocusNode();
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    if (widget.focusNode == null) {
      _focusNode.dispose();
    } else {
      _focusNode.onKeyEvent = null;
    }
    super.dispose();
  }

  void _activate() {
    if (!_isActivated && mounted) {
      setState(() => _isActivated = true);
      _focusNode.requestFocus();
      SystemChannels.textInput.invokeMethod('TextInput.show');
    }
  }

  void _deactivate() {
    if (_isActivated && mounted) {
      setState(() => _isActivated = false);
      SystemChannels.textInput.invokeMethod('TextInput.hide');
    }
  }

  void _onFocusChange() {
    if (mounted) {
      if (!_focusNode.hasFocus && _isActivated) {
        setState(() => _isActivated = false);
        SystemChannels.textInput.invokeMethod('TextInput.hide');
      }
      if (_isFocused != _focusNode.hasFocus) {
        setState(() => _isFocused = _focusNode.hasFocus);
        if (_focusNode.hasFocus) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.35,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          );
        }
      }
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent) {
      if (!_isActivated) {
        // Navigation mode: Arrows navigate between fields without trapping cursor
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          FocusScope.of(context).focusInDirection(TraversalDirection.down);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          FocusScope.of(context).focusInDirection(TraversalDirection.up);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          final moved = FocusScope.of(context).focusInDirection(TraversalDirection.left);
          return moved ? KeyEventResult.handled : KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          FocusScope.of(context).focusInDirection(TraversalDirection.right);
          return KeyEventResult.handled;
        }
        // OK / Enter / Select: Activate editing mode and summon keyboard
        if (event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) {
          _activate();
          return KeyEventResult.handled;
        }
      } else {
        // Active editing mode:
        // Remote Back / Escape: Exit editing mode, close keyboard, remain focused on field
        if (event.logicalKey == LogicalKeyboardKey.escape ||
            event.logicalKey == LogicalKeyboardKey.goBack) {
          _deactivate();
          return KeyEventResult.handled;
        }
        // D-Pad Down while editing: Deactivate and move to next field below
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          _deactivate();
          FocusScope.of(context).focusInDirection(TraversalDirection.down);
          return KeyEventResult.handled;
        }
        // D-Pad Up while editing: Deactivate and move to field above
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          _deactivate();
          FocusScope.of(context).focusInDirection(TraversalDirection.up);
          return KeyEventResult.handled;
        }
        // Enter key on single-line inputs with onSubmitted
        if (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) {
          if (widget.onSubmitted != null) {
            _deactivate();
            widget.onSubmitted?.call();
            return KeyEventResult.handled;
          }
        }
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final isFieldHighlighted = _isFocused || _isActivated;

    return PopScope(
      canPop: !_isActivated,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isActivated) {
          _deactivate();
        }
      },
      child: GestureDetector(
        onTap: _activate,
        child: AnimatedScale(
          scale: _isFocused ? 1.02 : 1.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              color: isFieldHighlighted ? AppColors.surfaceHighlight : const Color(0xFF161822),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isFieldHighlighted ? AppColors.primary : Colors.white.withValues(alpha: 0.12),
                width: isFieldHighlighted ? 2.2 : 1.5,
              ),
              boxShadow: isFieldHighlighted
                  ? [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: _isActivated ? 0.45 : 0.30),
                        blurRadius: _isActivated ? 18 : 14,
                        spreadRadius: _isActivated ? 2 : 1,
                      ),
                    ]
                  : null,
            ),
            child: TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              readOnly: !_isActivated,
              showCursor: _isActivated,
              onTap: _activate,
              obscureText: widget.obscureText,
              textInputAction: widget.textInputAction,
              style: const TextStyle(color: AppColors.textPrimary),
              onChanged: widget.onChanged,
              onSubmitted: (_) {
                _deactivate();
                widget.onSubmitted?.call();
              },
              decoration: InputDecoration(
                hintText: widget.hintText,
                labelText: widget.labelText,
                hintStyle: const TextStyle(color: AppColors.textTertiary),
                prefixIcon: widget.prefixIcon != null
                    ? IconTheme(
                        data: IconThemeData(
                          color: isFieldHighlighted ? AppColors.primary : AppColors.textSecondary,
                          size: 20,
                        ),
                        child: widget.prefixIcon!,
                      )
                    : null,
                suffixIcon: widget.suffixIcon,
                filled: true,
                fillColor: Colors.transparent,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
