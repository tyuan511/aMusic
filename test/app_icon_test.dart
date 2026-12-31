import 'package:amusic/ui/widgets/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(AppIcon.clearGlyphCache);

  testWidgets('reuses identical cached vector glyph across different colors', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              AppIcon(AppIcons.favorite, size: 20, color: Colors.red),
              AppIcon(AppIcons.favorite, size: 24, color: Colors.white),
              AppIcon(AppIcons.favorite, size: 18, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // All 3 icons share the exact same decoded ui.Path glyph.
    expect(AppIcon.cachedGlyphCount, 1);

    final renders = tester.allRenderObjects
        .whereType<RenderAppIcon>()
        .toSet()
        .toList();
    expect(renders, hasLength(3));
    expect(renders[0].color, Colors.red);
    expect(renders[1].color, Colors.white);
    expect(renders[2].color, Colors.grey);
    expect(renders[0].iconSize, 20);
    expect(renders[1].iconSize, 24);
    expect(renders[2].iconSize, 18);
  });

  test('filled mode fills closed silhouettes without filling open strokes', () {
    expect(AppIcon.hasClosedShape(AppIcons.play), isTrue);
    expect(AppIcon.hasClosedShape(AppIcons.favorite), isTrue);
    // Open stroke icon (chevronRight) must never receive solid fill.
    expect(AppIcon.hasClosedShape(AppIcons.chevronRight), isFalse);
  });

  testWidgets(
    'inherits IconTheme color, size, and opacity and stays centered under tight constraints',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: IconTheme(
                data: IconThemeData(
                  color: Colors.amber,
                  size: 19,
                  opacity: 0.5,
                ),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: AppIcon(AppIcons.search),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final render = tester.allRenderObjects
          .whereType<RenderAppIcon>()
          .toSet()
          .single;
      expect(render.iconSize, 19);
      expect(render.size, const Size(44, 44));
      expect(render.color, Colors.amber.withValues(alpha: 0.5));
      expect(render.getMinIntrinsicWidth(double.infinity), 19);
      expect(render.getMaxIntrinsicWidth(double.infinity), 19);
      expect(render.getMinIntrinsicHeight(double.infinity), 19);
      expect(render.getMaxIntrinsicHeight(double.infinity), 19);
    },
  );
}
