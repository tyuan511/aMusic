import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/config.dart';
import '../../theme/app_theme.dart';
import 'app_icon.dart';

/// Semantic tone of an [IslandToast].
enum IslandToastTone { info, success, warning, error }

/// Immutable payload displayed inside the Dynamic Island toast capsule.
@immutable
class IslandToastData {
  const IslandToastData({
    required this.id,
    required this.message,
    required this.tone,
    required this.duration,
    this.actionLabel,
    this.onAction,
  });

  /// Monotonically increasing sequence ID so identical messages still trigger
  /// a clean replacement transition and timer reset.
  final int id;
  final String message;
  final IslandToastTone tone;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// Manages the active [IslandToastData] and auto-dismiss timer.
class IslandToastController extends ChangeNotifier {
  IslandToastData? _current;
  Timer? _timer;
  int _nextId = 0;

  IslandToastData? get current => _current;
  bool get visible => _current != null;

  /// Default duration when the caller does not pass an explicit [duration].
  static Duration defaultDuration(
    IslandToastTone tone, {
    bool hasAction = false,
  }) {
    if (hasAction) return const Duration(seconds: 4);
    return switch (tone) {
      IslandToastTone.error ||
      IslandToastTone.warning => const Duration(seconds: 3),
      IslandToastTone.info ||
      IslandToastTone.success => const Duration(milliseconds: 2200),
    };
  }

  /// Shows (or smoothly replaces) the active island toast.
  void show(
    String message, {
    IslandToastTone tone = IslandToastTone.info,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    final hasAction = actionLabel != null && onAction != null;
    final effectiveDuration =
        duration ?? defaultDuration(tone, hasAction: hasAction);
    _timer?.cancel();
    _current = IslandToastData(
      id: ++_nextId,
      message: trimmed,
      tone: tone,
      duration: effectiveDuration,
      actionLabel: hasAction ? actionLabel : null,
      onAction: hasAction ? onAction : null,
    );
    notifyListeners();
    _timer = Timer(effectiveDuration, dismiss);
  }

  /// Dismisses the active toast immediately.
  void dismiss() {
    _timer?.cancel();
    _timer = null;
    if (_current == null) return;
    _current = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Global controller mounted by [IslandToastHost] in `AmusicApp`.
final IslandToastController islandToastController = IslandToastController();

/// Displays a sleek top Dynamic Island-style floating pill toast.
void showIslandToast(
  String message, {
  IslandToastTone tone = IslandToastTone.info,
  Duration? duration,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  islandToastController.show(
    message,
    tone: tone,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// Dismisses the currently visible island toast, if any.
void dismissIslandToast() => islandToastController.dismiss();

/// Hosts the Dynamic Island toast above routes, dialogs, and modal sheets.
class IslandToastHost extends StatefulWidget {
  const IslandToastHost({
    super.key,
    required this.child,
    this.controller,
  });

  final Widget child;

  /// Optional controller override for isolated tests; defaults to
  /// [islandToastController].
  final IslandToastController? controller;

  @override
  State<IslandToastHost> createState() => _IslandToastHostState();
}

class _IslandToastHostState extends State<IslandToastHost>
    with TickerProviderStateMixin {
  IslandToastController get _controller =>
      widget.controller ?? islandToastController;

  late final AnimationController _visibility = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
    reverseDuration: const Duration(milliseconds: 220),
  );

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  IslandToastData? _rendered;
  double _dragOffsetY = 0;

  @override
  void initState() {
    super.initState();
    _rendered = _controller.current;
    if (_rendered != null) {
      _visibility.value = 1;
    }
    _controller.addListener(_onChanged);
    _visibility.addStatusListener(_onAnimationStatus);
  }

  @override
  void didUpdateWidget(IslandToastHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldController = oldWidget.controller ?? islandToastController;
    final nextController = _controller;
    if (!identical(oldController, nextController)) {
      oldController.removeListener(_onChanged);
      nextController.addListener(_onChanged);
      _onChanged();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _visibility.removeStatusListener(_onAnimationStatus);
    _visibility.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _controller.current == null) {
      if (_rendered != null && mounted) {
        setState(() {
          _rendered = null;
          _dragOffsetY = 0;
        });
      }
    }
  }

  void _onChanged() {
    final next = _controller.current;
    if (next != null) {
      final replacing = _rendered != null && _visibility.value > 0.5;
      setState(() {
        _rendered = next;
        _dragOffsetY = 0;
      });
      if (_visibility.status != AnimationStatus.forward &&
          _visibility.status != AnimationStatus.completed) {
        _visibility.forward();
      } else if (replacing && !context.lowPerformance) {
        // Gentle micro-pulse so replacement feels tactile without blinking out.
        _pulse.forward(from: 0);
      }
    } else if (_rendered != null) {
      _visibility.reverse();
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    setState(() {
      final next = _dragOffsetY + details.delta.dy;
      // Full tracking upward, damped elastic resistance downward.
      _dragOffsetY = next < 0 ? next.clamp(-72.0, 0.0) : next * 0.22;
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_dragOffsetY < -18 || velocity < -260) {
      _controller.dismiss();
    } else {
      setState(() => _dragOffsetY = 0);
    }
  }

  void _onActionPressed(IslandToastData data) {
    final callback = data.onAction;
    _controller.dismiss();
    callback?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_rendered != null) _buildOverlay(context, _rendered!),
      ],
    );
  }

  Widget _buildOverlay(BuildContext context, IslandToastData data) {
    final media = MediaQuery.of(context);
    final lowPerf = context.lowPerformance;
    final topGap = Platforms.isDesktop ? 16.0 : 10.0;
    final topOffset = media.padding.top + topGap;
    final maxWidth = math.max(
      180.0,
      math.min(media.size.width - 32.0, 420.0),
    );
    final active = _controller.visible;

    return Positioned(
      top: topOffset,
      left: 16,
      right: 16,
      child: Align(
        alignment: Alignment.topCenter,
        child: IgnorePointer(
          ignoring: !active,
          child: Semantics(
            liveRegion: true,
            label: data.message,
            child: AnimatedBuilder(
              animation: Listenable.merge([_visibility, _pulse]),
              builder: (context, child) {
                final t = _visibility.value;
                final opacity = Curves.easeOut.transform(t).clamp(0.0, 1.0);
                if (lowPerf) {
                  return Opacity(opacity: opacity, child: child);
                }
                final isReversing =
                    _visibility.status == AnimationStatus.reverse;
                final motionT = isReversing
                    ? Curves.easeInCubic.transform(t)
                    : const Cubic(0.22, 1.12, 0.36, 1.0).transform(t);
                final slideY = (1 - motionT) * (isReversing ? -16.0 : -22.0);
                final baseScale = isReversing
                    ? 0.92 + 0.08 * motionT
                    : 0.86 + 0.14 * motionT;
                // Subtle +2% tactile pop on in-place replacement.
                final pulseWave = math.sin(_pulse.value * math.pi) * 0.02;
                return Opacity(
                  opacity: opacity,
                  child: Transform.translate(
                    offset: Offset(0, slideY + _dragOffsetY),
                    child: Transform.scale(
                      scale: (baseScale + pulseWave).clamp(0.75, 1.06),
                      alignment: Alignment.topCenter,
                      child: child,
                    ),
                  ),
                );
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _controller.dismiss,
                onVerticalDragUpdate: _onVerticalDragUpdate,
                onVerticalDragEnd: _onVerticalDragEnd,
                child: Material(
                  type: MaterialType.transparency,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: IslandToastPill(
                      data: data,
                      lowPerformance: lowPerf,
                      onAction: data.onAction == null
                          ? null
                          : () => _onActionPressed(data),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Visual Dynamic Island capsule rendered by [IslandToastHost] (and reusable
/// directly in golden/snapshot tests).
class IslandToastPill extends StatelessWidget {
  const IslandToastPill({
    super.key,
    required this.data,
    this.lowPerformance = false,
    this.onAction,
  });

  final IslandToastData data;
  final bool lowPerformance;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final surfaces = context.surfaces;
    final background =
        isDark ? const Color(0xFF1F1F26) : const Color(0xFF141417);
    final borderColor = Colors.white.withValues(alpha: isDark ? 0.14 : 0.12);

    final content = AnimatedSwitcher(
      duration: lowPerformance
          ? const Duration(milliseconds: 120)
          : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previousChildren, ?currentChild],
      ),
      child: Row(
        key: ValueKey(data.id),
        mainAxisSize: MainAxisSize.min,
        children: [
          _ToneLeading(tone: data.tone, accent: surfaces.lime),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              data.message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFF7F7FA),
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                height: 1.32,
                letterSpacing: -0.1,
              ),
            ),
          ),
          if (data.actionLabel != null && onAction != null) ...[
            const SizedBox(width: 12),
            _ActionPill(
              label: data.actionLabel!,
              accent: surfaces.lime,
              onAccent: surfaces.onLime,
              onPressed: onAction!,
            ),
          ],
        ],
      ),
    );

    final pill = DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
        border: Border.all(color: borderColor, width: 0.9),
        boxShadow: lowPerformance
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.24),
                  blurRadius: 24,
                  spreadRadius: -4,
                  offset: const Offset(0, 10),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.12),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          9,
          data.actionLabel != null ? 8 : 16,
          9,
        ),
        child: lowPerformance
            ? content
            : AnimatedSize(
                duration: const Duration(milliseconds: 240),
                curve: const Cubic(0.2, 0.9, 0.2, 1.0),
                alignment: Alignment.center,
                child: content,
              ),
      ),
    );

    return RepaintBoundary(child: pill);
  }
}

class _ToneLeading extends StatelessWidget {
  const _ToneLeading({required this.tone, required this.accent});

  final IslandToastTone tone;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return switch (tone) {
      IslandToastTone.info => Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.10),
          shape: BoxShape.circle,
        ),
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: accent,
            shape: BoxShape.circle,
          ),
        ),
      ),
      IslandToastTone.success => Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF34D399).withValues(alpha: 0.18),
          shape: BoxShape.circle,
        ),
        child: const AppIcon(
          AppIcons.check,
          size: 13,
          strokeWidth: 2.2,
          color: Color(0xFF34D399),
        ),
      ),
      IslandToastTone.warning => Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFFBBF24).withValues(alpha: 0.18),
          shape: BoxShape.circle,
        ),
        child: const AppIcon(
          AppIcons.infoOutline,
          size: 13,
          strokeWidth: 2.0,
          color: Color(0xFFFBBF24),
        ),
      ),
      IslandToastTone.error => Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFFF6B6B).withValues(alpha: 0.18),
          shape: BoxShape.circle,
        ),
        child: const AppIcon(
          AppIcons.errorOutline,
          size: 13,
          strokeWidth: 2.0,
          color: Color(0xFFFF6B6B),
        ),
      ),
    };
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.label,
    required this.accent,
    required this.onAccent,
    required this.onPressed,
  });

  final String label;
  final Color accent;
  final Color onAccent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPressed,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: onAccent,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1.15,
            ),
          ),
        ),
      ),
    );
  }
}
