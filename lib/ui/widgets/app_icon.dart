import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoDynamicColor;
import 'package:flutter/material.dart';

import 'app_icon_data.dart';

export 'app_icon_data.dart' show AppIconData, AppIcons;

/// One decoded sub-path of an [AppIconData].
class _DecodedShape {
  const _DecodedShape(
    this.path, {
    required this.closed,
    required this.squareCap,
  });

  final ui.Path path;
  final bool closed;
  final bool squareCap;
}

/// Decoded vector glyph cached across all [AppIcon] instances.
class DecodedIconGlyph {
  const DecodedIconGlyph(this._shapes);

  final List<_DecodedShape> _shapes;

  bool get hasClosedShape => _shapes.any((s) => s.closed);
}

/// High-performance native vector icon renderer with static [ui.Path] caching
/// and direct GPU [Canvas.drawPath] painting.
///
/// Replaces runtime SVG XML serialization/parsing and `ColorFilter.mode`
/// offscreen layers with pre-compiled binary path commands on a 24x24 viewBox.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth = 1.75,
    this.filled = false,
    this.semanticLabel,
    this.matchTextDirection = false,
  });

  final AppIconData icon;
  final double? size;
  final Color? color;
  final double strokeWidth;

  /// Fills closed geometric silhouettes (e.g. play, pause, favorite, thumbUp).
  /// Open strokes are never filled so icons stay crisp.
  final bool filled;
  final String? semanticLabel;
  final bool matchTextDirection;

  static const int _opMoveTo = 0;
  static const int _opLineTo = 1;
  static const int _opCubicTo = 2;
  static const int _opClose = 3;
  static const int _opCircle = 4;
  static const int _opEndPath = 5;

  static final Map<int, DecodedIconGlyph> _glyphCache = {};

  static DecodedIconGlyph _decode(AppIconData icon) {
    final cached = _glyphCache[icon.id];
    if (cached != null) return cached;

    final bytes = base64Decode(icon.b64);
    final view = ByteData.sublistView(bytes);
    final shapes = <_DecodedShape>[];
    var path = ui.Path();
    var hasOps = false;
    var offset = 0;

    double q(int pos) => view.getInt16(pos, Endian.little) * 0.001;

    while (offset < bytes.length) {
      final op = bytes[offset++];
      switch (op) {
        case _opMoveTo:
          path.moveTo(q(offset), q(offset + 2));
          offset += 4;
          hasOps = true;
        case _opLineTo:
          path.lineTo(q(offset), q(offset + 2));
          offset += 4;
          hasOps = true;
        case _opCubicTo:
          path.cubicTo(
            q(offset),
            q(offset + 2),
            q(offset + 4),
            q(offset + 6),
            q(offset + 8),
            q(offset + 10),
          );
          offset += 12;
          hasOps = true;
        case _opClose:
          path.close();
          hasOps = true;
        case _opCircle:
          final cx = q(offset);
          final cy = q(offset + 2);
          final r = q(offset + 4);
          offset += 6;
          path.addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
          hasOps = true;
        case _opEndPath:
          final flags = bytes[offset++];
          if (hasOps) {
            shapes.add(
              _DecodedShape(
                path,
                closed: (flags & 1) != 0,
                squareCap: (flags & 2) != 0,
              ),
            );
            path = ui.Path();
            hasOps = false;
          }
      }
    }

    final glyph = DecodedIconGlyph(List.unmodifiable(shapes));
    _glyphCache[icon.id] = glyph;
    return glyph;
  }

  /// Number of distinct decoded glyphs currently cached in memory.
  @visibleForTesting
  static int get cachedGlyphCount => _glyphCache.length;

  /// Whether [icon] has at least one closed shape eligible for [filled] mode.
  @visibleForTesting
  static bool hasClosedShape(AppIconData icon) => _decode(icon).hasClosedShape;

  /// Clears the static decoded glyph cache (tests only).
  @visibleForTesting
  static void clearGlyphCache() => _glyphCache.clear();

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final effectiveSize = size ?? iconTheme.size ?? 24.0;

    var effectiveColor =
        color ??
        iconTheme.color ??
        DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onSurface;

    final iconOpacity = iconTheme.opacity ?? 1.0;
    if (iconOpacity < 1.0) {
      effectiveColor = effectiveColor.withValues(
        alpha: (effectiveColor.a * iconOpacity).clamp(0.0, 1.0),
      );
    }
    if (effectiveColor is CupertinoDynamicColor) {
      effectiveColor = CupertinoDynamicColor.resolve(effectiveColor, context);
    }

    final flipHorizontal =
        matchTextDirection && Directionality.of(context) == TextDirection.rtl;

    final glyph = _decode(icon);
    final leaf = _VectorIconLeaf(
      glyph: glyph,
      iconSize: effectiveSize,
      color: effectiveColor,
      strokeWidth: strokeWidth,
      filled: filled,
      flipHorizontal: flipHorizontal,
    );

    if (semanticLabel == null) return leaf;
    return Semantics(label: semanticLabel, child: leaf);
  }
}

class _VectorIconLeaf extends LeafRenderObjectWidget {
  const _VectorIconLeaf({
    required this.glyph,
    required this.iconSize,
    required this.color,
    required this.strokeWidth,
    required this.filled,
    required this.flipHorizontal,
  });

  final DecodedIconGlyph glyph;
  final double iconSize;
  final Color color;
  final double strokeWidth;
  final bool filled;
  final bool flipHorizontal;

  @override
  RenderAppIcon createRenderObject(BuildContext context) => RenderAppIcon(
    glyph: glyph,
    iconSize: iconSize,
    color: color,
    strokeWidth: strokeWidth,
    filled: filled,
    flipHorizontal: flipHorizontal,
  );

  @override
  void updateRenderObject(BuildContext context, RenderAppIcon renderObject) {
    renderObject
      ..glyph = glyph
      ..iconSize = iconSize
      ..color = color
      ..strokeWidth = strokeWidth
      ..filled = filled
      ..flipHorizontal = flipHorizontal;
  }
}

/// Directly paints a pre-compiled 24x24 vector icon without any widget wrapper,
/// SVG parser, or offscreen [ColorFilter] layer.
class RenderAppIcon extends RenderBox {
  RenderAppIcon({
    required this._glyph,
    required this._iconSize,
    required this._color,
    required this._strokeWidth,
    required this._filled,
    required this._flipHorizontal,
  });

  DecodedIconGlyph _glyph;
  set glyph(DecodedIconGlyph value) {
    if (identical(_glyph, value)) return;
    _glyph = value;
    markNeedsPaint();
  }

  double _iconSize;
  double get iconSize => _iconSize;
  set iconSize(double value) {
    if (_iconSize == value) return;
    _iconSize = value;
    markNeedsLayout();
  }

  Color _color;
  Color get color => _color;
  set color(Color value) {
    if (_color == value) return;
    _color = value;
    markNeedsPaint();
  }

  double _strokeWidth;
  double get strokeWidth => _strokeWidth;
  set strokeWidth(double value) {
    if (_strokeWidth == value) return;
    _strokeWidth = value;
    markNeedsPaint();
  }

  bool _filled;
  bool get filled => _filled;
  set filled(bool value) {
    if (_filled == value) return;
    _filled = value;
    markNeedsPaint();
  }

  bool _flipHorizontal;
  set flipHorizontal(bool value) {
    if (_flipHorizontal == value) return;
    _flipHorizontal = value;
    markNeedsPaint();
  }

  // Reusable paints avoid per-paint allocations on hot list scrolls.
  static final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  static final Paint _fillPaint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  @override
  bool get sizedByParent => false;

  @override
  double computeMinIntrinsicWidth(double height) => _iconSize;

  @override
  double computeMaxIntrinsicWidth(double height) => _iconSize;

  @override
  double computeMinIntrinsicHeight(double width) => _iconSize;

  @override
  double computeMaxIntrinsicHeight(double width) => _iconSize;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.constrain(Size.square(_iconSize));

  @override
  void performLayout() {
    size = constraints.constrain(Size.square(_iconSize));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_iconSize <= 0 || _color.a == 0) return;
    final canvas = context.canvas;
    final dx = offset.dx + (size.width - _iconSize) * 0.5;
    final dy = offset.dy + (size.height - _iconSize) * 0.5;
    final scale = _iconSize / 24.0;

    canvas.save();
    if (_flipHorizontal) {
      canvas.translate(dx + _iconSize, dy);
      canvas.scale(-scale, scale);
    } else {
      canvas.translate(dx, dy);
      canvas.scale(scale, scale);
    }

    _strokePaint
      ..color = _color
      ..strokeWidth = _strokeWidth;
    if (_filled) {
      _fillPaint.color = _color;
    }

    final shapes = _glyph._shapes;
    for (var i = 0; i < shapes.length; i++) {
      final shape = shapes[i];
      if (_filled && shape.closed) {
        canvas.drawPath(shape.path, _fillPaint);
      }
      _strokePaint.strokeCap = shape.squareCap
          ? StrokeCap.square
          : StrokeCap.round;
      canvas.drawPath(shape.path, _strokePaint);
    }

    canvas.restore();
  }
}
