import 'package:amusic/ui/widgets/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(AppIcon.clearSvgCache);

  testWidgets('reuses identical cached base SVG across different colors', (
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

    expect(find.byType(SvgPicture), findsNWidgets(3));
    // All 3 icons share the exact same monochrome cached SVG string.
    expect(AppIcon.cachedSvgCount, 1);

    final svgs = tester
        .widgetList<SvgPicture>(find.byType(SvgPicture))
        .toList();
    expect(svgs[0].colorFilter, const ColorFilter.mode(Colors.red, BlendMode.srcIn));
    expect(svgs[1].colorFilter, const ColorFilter.mode(Colors.white, BlendMode.srcIn));
    expect(svgs[2].colorFilter, const ColorFilter.mode(Colors.grey, BlendMode.srcIn));
  });

  test('filled mode fills closed silhouettes without filling open strokes', () {
    final playOutline = AppIcon.baseSvgFor(AppIcons.play, filled: false);
    final playFilled = AppIcon.baseSvgFor(AppIcons.play, filled: true);
    expect(playOutline.contains('fill="#000000"'), isFalse);
    expect(playFilled.contains('fill="#000000"'), isTrue);

    // Open stroke icon (chevronRight) must never receive solid fill.
    final chevronFilled = AppIcon.baseSvgFor(AppIcons.chevronRight, filled: true);
    expect(chevronFilled.contains('fill="#000000"'), isFalse);
  });

  testWidgets('inherits IconTheme color, size, and opacity and stays centered under tight constraints', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: IconTheme(
              data: IconThemeData(color: Colors.amber, size: 19, opacity: 0.5),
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

    final svg = tester.widget<SvgPicture>(find.byType(SvgPicture));
    expect(svg.width, 19);
    expect(svg.height, 19);
    // Under a 44x44 tight parent, the SvgPicture itself stays 19x19 centered.
    expect(tester.getSize(find.byType(SvgPicture)), const Size(19, 19));
    expect(
      svg.colorFilter,
      ColorFilter.mode(Colors.amber.withValues(alpha: 0.5), BlendMode.srcIn),
    );
  });
}
