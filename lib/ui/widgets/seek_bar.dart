import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../services/app.dart';
import '../../theme/app_theme.dart';

/// Repaint signal for progress painters while a song plays.
///
/// Fires about once per physical pixel of progress (between 30 Hz and 1 Hz)
/// instead of every frame: a vsync ticker would make the engine composite the
/// whole scene, glass blurs included, 60 times a second for a bar that moves a
/// few pixels. A plain timer only asks for a frame when the bar actually moved.
class ProgressPulse extends ChangeNotifier {
  ProgressPulse(this._interval);

  final Duration Function() _interval;
  Timer? _timer;

  bool get isActive => _timer != null;

  void start() {
    if (_timer != null) return;
    _timer = Timer(_interval(), _fire);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _fire() {
    notifyListeners();
    // A listener may have stopped the pulse.
    if (_timer != null) _timer = Timer(_interval(), _fire);
  }

  /// Time the playhead needs to cross one of [pixels] across a track of
  /// [duration].
  static Duration intervalFor(Duration duration, double pixels) {
    if (duration <= Duration.zero || pixels <= 0) {
      return const Duration(milliseconds: 250);
    }
    final speed = app.player.clock.speed;
    final micros = duration.inMicroseconds / pixels / math.max(speed, 0.1);
    return Duration(microseconds: micros.clamp(33000, 1000000).round());
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

/// Seek bar that repaints directly via [CustomPainter.repaint] without
/// rebuilding any widget on playback ticks.
class SeekBar extends StatefulWidget {
  const SeekBar({
    super.key,
    this.color,
    this.compact = false,
    this.showTime = true,
    this.height = 26,
    this.onSeekStart,
    this.trackColor,
    this.spectrum = false,
    this.edge = false,
  });

  /// Unplayed part of the track; defaults to a faint grey.
  final Color? trackColor;

  /// Defaults to the album art accent.
  final Color? color;

  /// Thin line without a thumb, used by the mini player.
  final bool compact;
  final bool showTime;
  final double height;
  final VoidCallback? onSeekStart;

  /// Draws a static full-song loudness waveform from [app.player.spectrum]
  /// (falling back to a clean capsule bar while the envelope is loading).
  /// Enabled by the full-screen player; the mini player keeps the thin bar.
  final bool spectrum;

  /// A flat line glued to the top edge of the box (the docked mini player):
  /// square ends, with a thumb while hovered or dragged. The box is the hit
  /// area, so make it taller than the line.
  final bool edge;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  late final ProgressPulse _pulse = ProgressPulse(
    () => ProgressPulse.intervalFor(_duration, _pixels),
  );

  late final Listenable _repaint = widget.spectrum
      ? Listenable.merge([_pulse, app.player.spectrum])
      : _pulse;

  /// Track width in physical pixels, from the last layout.
  double _pixels = 0;

  /// False while an opaque route covers this bar (its [TickerMode] is off).
  bool _visible = true;

  bool _dragging = false;
  bool _hovering = false;
  bool _playing = false;
  double _dragFraction = 0;

  @override
  void initState() {
    super.initState();
    app.player.playback.addListener(_syncTicker);
    if (widget.spectrum) {
      app.player.currentSongId.addListener(_ensureSpectrum);
      _ensureSpectrum();
    }
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible != _visible) {
      _visible = visible;
      _syncTicker();
    }
  }

  void _ensureSpectrum() {
    if (!widget.spectrum) return;
    final song = app.player.currentSong;
    if (song != null) unawaited(app.player.ensureSpectrum(song));
  }

  void _syncTicker() {
    final playing = app.player.playback.value.playing;
    final shouldTick = playing && !_dragging && _visible;
    if (shouldTick && !_pulse.isActive) {
      _pulse.start();
    } else if (!shouldTick && _pulse.isActive) {
      _pulse.stop();
    }
    if (playing != _playing) {
      _playing = playing;
      // Repaint so the paused position is exact.
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    app.player.playback.removeListener(_syncTicker);
    if (widget.spectrum) {
      app.player.currentSongId.removeListener(_ensureSpectrum);
    }
    _pulse.dispose();
    super.dispose();
  }

  Duration get _duration {
    final fromPlayer = app.player.position.value.duration;
    if (fromPlayer > Duration.zero) return fromPlayer;
    return app.player.currentSong?.duration ?? Duration.zero;
  }

  void _onDragStart(DragStartDetails details, double width) {
    widget.onSeekStart?.call();
    setState(() {
      _dragging = true;
      _dragFraction = _fractionAt(details.localPosition.dx, width);
    });
    _syncTicker();
  }

  void _onDragUpdate(DragUpdateDetails details, double width) {
    setState(
      () => _dragFraction = _fractionAt(details.localPosition.dx, width),
    );
  }

  void _onDragEnd(DragEndDetails details) {
    final duration = _duration;
    final fraction = _dragFraction;
    setState(() => _dragging = false);
    _syncTicker();
    if (duration > Duration.zero) {
      final target = duration * fraction;
      app.player.clock.sync(target, running: app.player.playback.value.playing);
      app.player.seek(target);
    }
  }

  void _onTapUp(TapUpDetails details, double width) {
    final duration = _duration;
    if (duration == Duration.zero) return;
    final fraction = _fractionAt(details.localPosition.dx, width);
    final target = duration * fraction;
    app.player.clock.sync(target, running: app.player.playback.value.playing);
    app.player.seek(target);
  }

  double _fractionAt(double dx, double width) {
    if (width <= 0) return 0;
    return (dx / width).clamp(0.0, 1.0);
  }

  double _currentFraction() {
    if (_dragging) return _dragFraction;
    final duration = _duration;
    if (duration <= Duration.zero) return 0;
    return (app.player.clock.now().inMilliseconds / duration.inMilliseconds)
        .clamp(0.0, 1.0);
  }

  double _bufferedFraction() {
    if (_dragging) return 0;
    final state = app.player.position.value;
    if (state.duration <= Duration.zero) return 0;
    return (state.buffered.inMilliseconds / state.duration.inMilliseconds)
        .clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.color ?? AccentScope.of(context);
    final trackColor =
        widget.trackColor ??
        context.surfaces.textTertiary.withValues(alpha: 0.22);
    final lowPerformance = context.lowPerformance;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        _pixels = width * MediaQuery.devicePixelRatioOf(context);
        final gesture = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) => _onDragStart(details, width),
          onHorizontalDragUpdate: (details) => _onDragUpdate(details, width),
          onHorizontalDragEnd: _onDragEnd,
          onTapUp: (details) => _onTapUp(details, width),
          child: RepaintBoundary(
            child: SizedBox(
              height: widget.height,
              child: _activeAnimated(
                (active) => CustomPaint(
                  size: Size(width, widget.height),
                  painter: _SeekBarPainter(
                    repaint: _repaint,
                    fractionOf: _currentFraction,
                    bufferedOf: _bufferedFraction,
                    accent: accent,
                    trackColor: trackColor,
                    compact: widget.compact,
                    dragging: _dragging,
                    hovering: _hovering,
                    thumbColor: accent,
                    spectrum: widget.spectrum,
                    spectrumValuesOf: widget.spectrum
                        ? () => app.player.spectrum.value
                        : null,
                    glow: !lowPerformance,
                    edge: widget.edge,
                    active: active,
                    thumb: active,
                  ),
                ),
              ),
            ),
          ),
        );
        if (widget.compact && !widget.edge) return gesture;
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovering = true),
          onExit: (_) => setState(() => _hovering = false),
          child: gesture,
        );
      },
    );
  }

  /// Animates the hover/drag emphasis in and out for the styles that use it;
  /// other styles get a constant.
  Widget _activeAnimated(Widget Function(double active) builder) {
    if (!widget.edge && !widget.spectrum) return builder(0);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _dragging || _hovering ? 1.0 : 0.0),
      duration: AppMotion.quick,
      curve: AppMotion.enter,
      builder: (context, t, _) => builder(t),
    );
  }
}

/// Time labels below a [SeekBar]. Rebuilds at 5 Hz, which is invisible for text
/// and far cheaper than repainting at 60 Hz.
class SeekTimeRow extends StatelessWidget {
  const SeekTimeRow({super.key, this.style, this.remaining = false});

  final TextStyle? style;

  /// Show `-m:ss` remaining on the right instead of the total.
  final bool remaining;

  @override
  Widget build(BuildContext context) {
    final textStyle =
        style ??
        context.text.bodySmall?.copyWith(
          color: context.surfaces.textSecondary,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    return ValueListenableBuilder(
      valueListenable: app.player.position,
      builder: (context, state, _) {
        final duration = state.duration > Duration.zero
            ? state.duration
            : (app.player.currentSong?.duration ?? Duration.zero);
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(state.position.clock, style: textStyle),
            Text(
              remaining
                  ? remainingLabel(duration - state.position)
                  : duration.clock,
              style: textStyle,
            ),
          ],
        );
      },
    );
  }
}

class _SeekBarPainter extends CustomPainter {
  _SeekBarPainter({
    required super.repaint,
    required this.fractionOf,
    required this.bufferedOf,
    required this.accent,
    required this.trackColor,
    required this.compact,
    required this.dragging,
    required this.hovering,
    required this.thumbColor,
    required this.spectrum,
    required this.spectrumValuesOf,
    required this.glow,
    required this.edge,
    required this.active,
    required this.thumb,
  });

  final double Function() fractionOf;
  final double Function() bufferedOf;
  final bool hovering;
  final Color accent;
  final Color trackColor;
  final bool compact;
  final bool dragging;
  final Color thumbColor;
  final bool spectrum;
  final List<int> Function()? spectrumValuesOf;
  final bool glow;
  final bool edge;

  /// 0..1 hover/drag emphasis, eased by the widget.
  final double active;
  final double thumb;

  static final Paint _paint = Paint()..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    final fraction = fractionOf();
    final buffered = bufferedOf();
    if (spectrum) {
      _paintSpectrum(canvas, size, fraction, buffered);
      return;
    }
    if (edge) {
      const thickness = 2.5;
      _paint
        ..shader = null
        ..color = trackColor;
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, thickness), _paint);
      _paint.color = accent;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * fraction, thickness),
        _paint,
      );
      if (thumb > 0) {
        final thumbRadius = (dragging ? 7.0 : 6.0) * thumb;
        _paint.color = thumbColor.withValues(alpha: thumb);
        canvas.drawCircle(
          Offset(size.width * fraction, thickness / 2),
          thumbRadius,
          _paint,
        );
      }
      return;
    }
    final thickness = compact ? 2.5 : (dragging || hovering ? 5.0 : 4.0);
    final centerY = size.height / 2;
    final radius = Radius.circular(thickness / 2);
    final trackRect = Rect.fromLTWH(
      0,
      centerY - thickness / 2,
      size.width,
      thickness,
    );

    _paint
      ..shader = null
      ..color = trackColor;
    canvas.drawRRect(RRect.fromRectAndRadius(trackRect, radius), _paint);

    if (!compact && buffered > fraction) {
      final bufferedRect = Rect.fromLTWH(
        0,
        centerY - thickness / 2,
        size.width * buffered,
        thickness,
      );
      _paint.color = trackColor.withValues(alpha: 0.55);
      canvas.drawRRect(RRect.fromRectAndRadius(bufferedRect, radius), _paint);
    }

    final progressRect = Rect.fromLTWH(
      0,
      centerY - thickness / 2,
      size.width * fraction,
      thickness,
    );
    _paint.color = accent;
    canvas.drawRRect(RRect.fromRectAndRadius(progressRect, radius), _paint);

    if (compact) return;

    final thumbRadius = dragging ? 8.5 : (hovering ? 7.5 : 6.5);
    final thumbX = size.width * fraction;
    if (dragging) {
      _paint.color = accent.withValues(alpha: 0.24);
      canvas.drawCircle(Offset(thumbX, centerY), thumbRadius + 3, _paint);
    }
    _paint.color = thumbColor;
    canvas.drawCircle(Offset(thumbX, centerY), thumbRadius, _paint);
  }

  void _paintSpectrum(
    Canvas canvas,
    Size size,
    double fraction,
    double buffered,
  ) {
    _paint.shader = null;
    final playedX = size.width * fraction;
    final values = spectrumValuesOf?.call();
    final envelope = values == null || values.isEmpty
        ? null
        : _shapeSpectrum(values);

    final useLayer = active > 0;
    if (useLayer) {
      canvas.saveLayer(
        Rect.fromLTRB(-12, 0, size.width + 12, size.height),
        Paint(),
      );
    }

    if (envelope != null && size.width >= 24) {
      _paintWaveform(canvas, size, envelope, playedX, buffered);
    } else {
      // Clean capsule fallback while the track envelope is still analysing.
      final centerY = size.height / 2;
      final thickness = 6 + 2 * active;
      final radius = Radius.circular(thickness / 2);
      final trackRect = Rect.fromLTWH(
        0,
        centerY - thickness / 2,
        size.width,
        thickness,
      );

      _paint.color = trackColor;
      canvas.drawRRect(RRect.fromRectAndRadius(trackRect, radius), _paint);

      if (buffered > fraction) {
        final bufferedRect = Rect.fromLTWH(
          0,
          centerY - thickness / 2,
          size.width * buffered,
          thickness,
        );
        _paint.color = trackColor.withValues(
          alpha: math.min(1, trackColor.a * 1.5),
        );
        canvas.drawRRect(RRect.fromRectAndRadius(bufferedRect, radius), _paint);
      }

      if (playedX > 0) {
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, 0, playedX, size.height));
        _paint.color = accent;
        canvas.drawRRect(RRect.fromRectAndRadius(trackRect, radius), _paint);
        canvas.restore();
      }
    }

    if (useLayer) {
      final centerY = size.height / 2;
      final thumbRadius = (dragging ? 6.5 : 5.5) * active;
      final clearRadius = thumbRadius + 2.5 * active;
      final thumbX = playedX
          .clamp(thumbRadius, math.max(thumbRadius, size.width - thumbRadius))
          .toDouble();
      final center = Offset(thumbX, centerY);
      // Punch a transparent gap matching the waveform bar spacing so the
      // backdrop shows through cleanly instead of a harsh halo.
      _paint
        ..blendMode = BlendMode.dstOut
        ..color = Colors.white.withValues(alpha: active);
      canvas.drawCircle(center, clearRadius, _paint);
      _paint
        ..blendMode = BlendMode.srcOver
        ..color = accent.withValues(alpha: accent.a * active);
      canvas.drawCircle(center, thumbRadius, _paint);
      canvas.restore();
    }
  }

  /// Static full-song waveform pooled evenly across [size.width], clipped at
  /// [playedX] so progress sweeps smoothly across each bar without jitter.
  void _paintWaveform(
    Canvas canvas,
    Size size,
    List<double> envelope,
    double playedX,
    double buffered,
  ) {
    const barWidth = 3.0;
    const minGap = 2.5;
    const minHeight = 4.0;
    final centerY = size.height / 2;
    final maxHeight = math.max(minHeight, size.height - 8.0);
    final count = ((size.width + minGap) / (barWidth + minGap)).floor().clamp(
      12,
      140,
    );
    final step = count > 1 ? (size.width - barWidth) / (count - 1) : 0.0;
    const radius = Radius.circular(barWidth / 2);
    final bufferedX = size.width * buffered;

    double levelForBar(int i) {
      final start = (i * envelope.length / count).floor();
      final end = math.max(start + 1, ((i + 1) * envelope.length / count).ceil());
      var sum = 0.0;
      var n = 0;
      for (var k = start; k < end && k < envelope.length; k++) {
        sum += envelope[k];
        n++;
      }
      return n == 0 ? 0.0 : sum / n;
    }

    void drawPass(Color color) {
      _paint.color = color;
      for (var i = 0; i < count; i++) {
        final x = i * step;
        final level = levelForBar(i);
        final h = minHeight + (maxHeight - minHeight) * level;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, centerY - h / 2, barWidth, h),
            radius,
          ),
          _paint,
        );
      }
    }

    drawPass(trackColor);

    if (bufferedX > playedX) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(playedX, 0, bufferedX - playedX, size.height));
      drawPass(
        trackColor.withValues(alpha: math.min(1, trackColor.a * 1.6)),
      );
      canvas.restore();
    }

    if (playedX > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, playedX, size.height));
      drawPass(accent);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_SeekBarPainter old) =>
      old.accent != accent ||
      old.compact != compact ||
      old.dragging != dragging ||
      old.hovering != hovering ||
      old.trackColor != trackColor ||
      old.spectrum != spectrum ||
      old.glow != glow ||
      old.edge != edge ||
      old.active != active ||
      old.thumb != thumb;
}

/// `-2:15`; clamps negative remainders to `-0:00`.
String remainingLabel(Duration remaining) =>
    '-${(remaining.isNegative ? Duration.zero : remaining).clock}';

final _shapedSpectra = Expando<List<double>>('shapedSpectrum');

/// Stretches the engine's envelope so the bar has real hills and valleys.
List<double> _shapeSpectrum(List<int> values) {
  final cached = _shapedSpectra[values];
  if (cached != null) return cached;
  final sorted = [...values]..sort();
  int at(double q) => sorted[((sorted.length - 1) * q).round()];
  final low = at(0.08).toDouble();
  final spread = math.max(1.0, at(0.96) - low);
  final shaped = List<double>.unmodifiable(
    values.map((v) => math.pow(((v - low) / spread).clamp(0.0, 1.0), 1.2)),
  );
  _shapedSpectra[values] = shaped;
  return shaped;
}
