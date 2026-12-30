import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/song.dart';
import '../../router.dart';
import '../../services/app.dart';
import '../../theme/app_theme.dart';
import '../login/login_dialog.dart';
import 'app_icon.dart';
import 'island_toast.dart';
import 'kit.dart';

/// Heart button bound to the liked-songs set.
///
/// Listens to `library.likedIds` so every visible row updates after one tap.
/// Liking pops the heart and fires a small particle burst; the burst
/// controller is allocated lazily only while bursting so scrolled song lists
/// do not keep hundreds of idle animation controllers alive.
class LikeButton extends StatefulWidget {
  const LikeButton({
    super.key,
    required this.songId,
    this.size = 20,
    this.hitSize,
    this.color,
    this.disabledColor,
    this.likedOverride,
    this.onToggled,
  });

  final int songId;
  final double size;

  /// Square layout/touch area; defaults to `size + 16`.
  final double? hitSize;

  /// Icon colour when not liked; defaults to [AppSurfaces.textTertiary].
  final Color? color;

  /// Icon colour when [songId] is not a cloud song (<= 0).
  final Color? disabledColor;

  /// Lets a caller (e.g. the now playing screen) drive the state itself.
  final bool? likedOverride;
  final ValueChanged<bool>? onToggled;

  @override
  State<LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<LikeButton>
    with SingleTickerProviderStateMixin {
  AnimationController? _burst;
  Animation<double>? _popScale;
  bool _bursting = false;

  static final _popTween = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.82,
        end: 1.24,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 22,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.24,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 28,
    ),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 50),
  ]);

  void _triggerBurst() {
    final controller = _burst ??=
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 520),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() => _bursting = false);
          }
        });
    _popScale ??= _popTween.animate(controller);
    setState(() => _bursting = true);
    controller.forward(from: 0);
  }

  @override
  void dispose() {
    _burst?.dispose();
    super.dispose();
  }

  Future<void> _toggle(bool isLiked) async {
    if (!await app.session.ensureSignedIn()) {
      showIslandToast(
        '登录后才能收藏歌曲',
        tone: IslandToastTone.warning,
        actionLabel: '登录',
        onAction: () {
          final target = mounted ? context : rootNavigatorKey.currentContext;
          if (target != null) showLoginDialog(target);
        },
      );
      return;
    }
    if (!mounted) return;
    if (!isLiked) _triggerBurst();
    final ok = await app.library.toggleLike(widget.songId, like: !isLiked);
    widget.onToggled?.call(ok ? !isLiked : isLiked);
    if (!ok) {
      showIslandToast('操作失败，请稍后重试', tone: IslandToastTone.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final heart = context.accentInk;
    final inactive = widget.color ?? context.surfaces.textTertiary;
    final disabled = widget.disabledColor ?? inactive.withValues(alpha: 0.38);
    final enabled = widget.songId > 0;
    final box = widget.hitSize ?? (widget.size + 16);
    return ValueListenableBuilder(
      valueListenable: app.library.likedIds,
      builder: (context, liked, _) {
        final isLiked =
            enabled && (widget.likedOverride ?? liked.contains(widget.songId));
        final icon = AppIcon(
          AppIcons.favorite,
          size: widget.size,
          color: !enabled ? disabled : (isLiked ? heart : inactive),
          filled: isLiked,
        );
        final label = isLiked ? '取消喜欢' : '喜欢';
        return Tooltip(
          message: label,
          child: Pressable(
            onTap: enabled ? () => _toggle(isLiked) : null,
            pressedScale: 0.85,
            hoverScale: 1.1,
            semanticLabel: label,
            child: SizedBox(
              width: box,
              height: box,
              child: _bursting && _burst != null && _popScale != null
                  ? Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _BurstPainter(
                                  animation: _burst!,
                                  colors: [heart, heart.withValues(alpha: 0.6)],
                                ),
                              ),
                            ),
                          ),
                        ),
                        ScaleTransition(scale: _popScale!, child: icon),
                      ],
                    )
                  : Center(child: icon),
            ),
          ),
        );
      },
    );
  }
}

/// Eight dots flying outwards and fading, drawn only while animating.
class _BurstPainter extends CustomPainter {
  _BurstPainter({required this.animation, required this.colors})
    : super(repaint: animation);

  final Animation<double> animation;
  final List<Color> colors;

  static final Paint _dotPaint = Paint();
  static final Paint _ringPaint = Paint()..style = PaintingStyle.stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t == 0 || t == 1) return;
    final center = size.center(Offset.zero);
    final eased = Curves.easeOutCubic.transform(t);
    final distance = size.shortestSide * (0.25 + 0.55 * eased);
    final radius = (1 - t) * size.shortestSide * 0.07 + 0.6;
    for (var i = 0; i < 8; i++) {
      final angle = i * math.pi / 4 + math.pi / 8;
      final base = colors[i % colors.length];
      _dotPaint.color = base.withValues(alpha: base.a * (1 - t));
      canvas.drawCircle(
        center + Offset(math.cos(angle), math.sin(angle)) * distance,
        radius,
        _dotPaint,
      );
    }
    _ringPaint
      ..strokeWidth = 1.6 * (1 - t)
      ..color = colors.first.withValues(alpha: (1 - t) * 0.7);
    canvas.drawCircle(center, size.shortestSide * 0.45 * eased, _ringPaint);
  }

  @override
  bool shouldRepaint(_BurstPainter oldDelegate) => oldDelegate.colors != colors;
}

/// Labels for the small tags after a song title, in display order.
///
/// `无版权` (greyed out) wins over everything; otherwise VIP / 试听 / 数字专辑
/// from the fee and SQ / Hi-Res from the best quality the account may stream.
List<String> songBadgeLabels(Song song) {
  if (!song.playable) return const ['无版权'];
  final fee = song.fee;
  final maxLevel = song.maxLevel;
  final level = maxLevel == null ? null : AudioLevel.fromValue(maxLevel);
  final quality = level == null
      ? null
      : (level.bitrate >= AudioLevel.hires.bitrate
            ? 'Hi-Res'
            : (level == AudioLevel.lossless ? 'SQ' : null));
  final feeLabel = switch (fee) {
    SongFee.vip => 'VIP',
    SongFee.trial => '试听',
    SongFee.album => '数字专辑',
    SongFee.free => null,
  };
  if (feeLabel == null && quality == null) return const [];
  if (feeLabel != null && quality != null) return [feeLabel, quality];
  return [feeLabel ?? quality!];
}

/// Small tags that mark VIP / paid / preview / quality / unavailable tracks.
class SongBadge extends StatelessWidget {
  const SongBadge({super.key, required this.song, this.fontSize = 10});

  final Song song;
  final double fontSize;

  static final Map<(String, String?, double), double> _labelWidthCache = {};

  static double _measureLabel(
    String label,
    TextStyle style,
    TextScaler scaler,
  ) {
    final scaledSize = scaler.scale(style.fontSize ?? 9.5);
    final key = (label, style.fontFamily, scaledSize);
    final cached = _labelWidthCache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width + TagBadge.horizontalInset;
    painter.dispose();
    if (_labelWidthCache.length > 64) _labelWidthCache.clear();
    _labelWidthCache[key] = width;
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final labels = songBadgeLabels(song);
    if (labels.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          TagBadge(labels[i], color: badgeColor(context, labels[i])),
        ],
      ],
    );
  }

  /// Horizontal space the tags of [song] need under the current theme, font
  /// and text scale, cached by label so scrolling never runs [TextPainter].
  static double measureWidth(BuildContext context, Song song) {
    final labels = songBadgeLabels(song);
    if (labels.isEmpty) return 0;
    final style = DefaultTextStyle.of(context).style.merge(TagBadge.textStyle);
    final scaler = MediaQuery.textScalerOf(context);
    var width = 0.0;
    for (var i = 0; i < labels.length; i++) {
      width += _measureLabel(labels[i], style, scaler);
      if (i > 0) width += 4;
    }
    return width;
  }

  /// Tint of a badge label.
  static Color badgeColor(BuildContext context, String label) {
    final s = context.surfaces;
    return switch (label) {
      'VIP' || '数字专辑' => const Color(0xFFE0B76A),
      'SQ' || 'Hi-Res' => context.colors.primary,
      '试听' => s.lavender,
      _ => s.textTertiary,
    };
  }
}
