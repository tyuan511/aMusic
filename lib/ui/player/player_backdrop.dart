import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../services/app.dart';
import '../../theme/app_theme.dart';
import '../widgets/motion.dart';

/// Flowing album colour backdrop of the now playing screen.
///
/// Five soft colour fields from [AccentService.palette] drift on closed
/// Lissajous paths (one loop every [loop]) over a near black base, under a
/// darkening vignette so white text stays legible. The painter repaints on
/// the shared ~30 fps [AmbientClock] and only while music plays; a track
/// change cross-fades the palette over 650 ms. It keeps still while
/// `settings.useDynamicBackground` is false (also in low performance mode).
class PlayerBackdrop extends StatefulWidget {
  const PlayerBackdrop({super.key});

  static const Duration loop = Duration(seconds: 11);

  @override
  State<PlayerBackdrop> createState() => _PlayerBackdropState();
}

class _PlayerBackdropState extends State<PlayerBackdrop>
    with SingleTickerProviderStateMixin, AmbientMotion {
  final Stopwatch _clock = Stopwatch();
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
    value: 1,
  );
  final ValueNotifier<double> _phase = ValueNotifier(0);

  List<Color> _from = const [];
  List<Color> _to = const [];

  @override
  void initState() {
    super.initState();
    _to = app.accent.palette.value;
    app.accent.palette.addListener(_onPalette);
    app.settings.addListener(_syncTicker);
    app.player.playback.addListener(_syncTicker);
    _syncTicker();
  }

  @override
  void dispose() {
    app.accent.palette.removeListener(_onPalette);
    app.settings.removeListener(_syncTicker);
    app.player.playback.removeListener(_syncTicker);
    _fade.dispose();
    _phase.dispose();
    super.dispose();
  }

  void _onPalette() {
    final next = app.accent.palette.value;
    if (next.isEmpty) return; // keep the old colours while the next loads
    setState(() {
      _from = _blend(_from, _to, _fade.value);
      _to = next;
    });
    _fade.forward(from: 0);
  }

  void _syncTicker() {
    final animate =
        app.settings.value.useDynamicBackground &&
        app.player.playback.value.playing;
    if (animate == ambientRunning) return;
    if (animate) {
      _clock.start();
    } else {
      _clock.stop();
    }
    runAmbient(animate);
  }

  @override
  void onAmbientTick() {
    _phase.value =
        (_clock.elapsedMilliseconds % PlayerBackdrop.loop.inMilliseconds) /
        PlayerBackdrop.loop.inMilliseconds;
  }

  static List<Color> _blend(List<Color> a, List<Color> b, double t) {
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;
    return [
      for (var i = 0; i < 5; i++)
        Color.lerp(a[i % a.length], b[i % b.length], t)!,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final fallback = [
      ...context.surfaces.brandGradient,
      context.surfaces.plum,
      context.surfaces.lavender,
    ];
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _MeshPainter(
            phase: _phase,
            fade: _fade,
            from: _from.isEmpty ? fallback : _from,
            to: _to.isEmpty ? fallback : _to,
            dark: context.isDark,
          ),
        ),
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter({
    required this.phase,
    required this.fade,
    required this.from,
    required this.to,
    required this.dark,
  }) : super(repaint: Listenable.merge([phase, fade]));

  final ValueNotifier<double> phase;
  final Animation<double> fade;
  final List<Color> from;
  final List<Color> to;
  final bool dark;

  static const Color _base = Color(0xFF07070A);
  static const Color _lightBase = Color(0xFFF7F7F3);

  // Integer frequencies keep every path closed over one loop.
  static const List<(double, double, int, int, double, double)> _paths = [
    (0.22, 0.24, 1, 1, 0.0, 0.95),
    (0.78, 0.30, -1, 2, 1.3, 0.85),
    (0.40, 0.66, 2, -1, 2.6, 0.9),
    (0.82, 0.80, 1, -2, 3.9, 0.75),
    (0.12, 0.88, -2, 1, 5.1, 0.7),
  ];

  final Paint _basePaint = Paint();
  final Paint _blobPaint = Paint();
  final Paint _washPaint1 = Paint();
  final Paint _washPaint2 = Paint();
  Size? _cachedSize;
  bool? _cachedDark;

  void _ensureWashShaders(Size size) {
    if (_cachedSize == size && _cachedDark == dark) return;
    _cachedSize = size;
    _cachedDark = dark;
    final rect = Offset.zero & size;
    if (!dark) {
      _washPaint1.shader = ui.Gradient.linear(
        rect.topCenter,
        rect.bottomCenter,
        const [Color(0x47FFFFFF), Color(0x5CFFFFFF), Color(0xC2FFFFFF)],
        const [0.0, 0.55, 1.0],
      );
      _washPaint2.shader = null;
    } else {
      _washPaint1.shader = ui.Gradient.radial(
        Offset(size.width * 0.5, size.height * 0.4),
        math.max(size.width, size.height) * 0.55,
        const [Color(0x52000000), Color(0xB1000000)],
        const [0.45, 1.0],
      );
      _washPaint2.shader = ui.Gradient.linear(
        rect.topCenter,
        rect.bottomCenter,
        const [Color(0x00000000), Color(0x00000000), Color(0x99000000)],
        const [0.0, 0.55, 1.0],
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    _basePaint.color = dark ? _base : _lightBase;
    canvas.drawRect(rect, _basePaint);
    final t = fade.value;
    final angle = phase.value * 2 * math.pi;
    final extent = math.max(size.width, size.height);
    for (var i = 0; i < _paths.length; i++) {
      final (x, y, fx, fy, seed, scale) = _paths[i];
      final color = t >= 1.0
          ? to[i % to.length]
          : Color.lerp(from[i % from.length], to[i % to.length], t)!;
      final center = Offset(
        size.width * (x + 0.16 * math.sin(fx * angle + seed)),
        size.height * (y + 0.12 * math.cos(fy * angle + seed * 0.7)),
      );
      final radius = extent * 0.62 * scale;
      _blobPaint.shader = ui.Gradient.radial(
        center,
        radius,
        [
          color.withValues(alpha: 0.78),
          color.withValues(alpha: 0.32),
          color.withValues(alpha: 0),
        ],
        const [0.0, 0.45, 1.0],
      );
      canvas.drawCircle(center, radius, _blobPaint);
    }
    _ensureWashShaders(size);
    canvas.drawRect(rect, _washPaint1);
    if (dark) {
      canvas.drawRect(rect, _washPaint2);
    }
  }

  @override
  bool shouldRepaint(_MeshPainter old) =>
      old.dark != dark || !identical(old.from, from) || !identical(old.to, to);
}
