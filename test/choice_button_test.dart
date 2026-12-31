import 'package:amusic/services/update_source.dart';
import 'package:amusic/theme/app_theme.dart';
import 'package:amusic/ui/settings/settings_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {Brightness brightness = Brightness.dark}) =>
    MaterialApp(
      theme: AppTheme.build(brightness),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppMetrics.gutter,
            vertical: 24,
          ),
          child: child,
        ),
      ),
    );

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets(
    'ChoiceButton<UpdateSource> renders every option on a single line with comfortable width near right edge',
    (tester) async {
      _setViewport(tester, const Size(390, 844));
      UpdateSource? selected;

      await tester.pumpWidget(
        _host(
          SettingsGroup(
            title: '关于',
            children: [
              SettingsTile(
                label: '更新源',
                subtitle: UpdateSource.github.description,
                trailing: ChoiceButton<UpdateSource>(
                  value: UpdateSource.github,
                  values: UpdateSource.values,
                  labelOf: (source) => source.label,
                  onSelected: (source) => selected = source,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pillRect = tester.getRect(find.byType(ChoiceButton<UpdateSource>));
      // Verify the pill sits near the right edge of the phone viewport.
      expect(pillRect.right, greaterThan(330));

      // Open the dropdown menu.
      await tester.tap(find.byType(ChoiceButton<UpdateSource>));
      await tester.pumpAndSettle();

      final items = find.byType(MenuItemButton);
      expect(items, findsNWidgets(UpdateSource.values.length));

      final menuMaterial = find
          .ancestor(of: items.first, matching: find.byType(Material))
          .first;
      final menuRect = tester.getRect(menuMaterial);

      // Menu has comfortable width (>= 180px), stays on screen, and has a
      // subtle vertical gap below the pill.
      expect(menuRect.width, greaterThanOrEqualTo(180));
      expect(menuRect.left, greaterThanOrEqualTo(0));
      expect(menuRect.right, lessThanOrEqualTo(390));
      expect(menuRect.top - pillRect.bottom, greaterThanOrEqualTo(4));

      // Every UpdateSource label must render on a single line without wrapping.
      for (final source in UpdateSource.values) {
        final itemFinder = find.descendant(
          of: items,
          matching: find.text(source.label),
        );
        expect(itemFinder, findsOneWidget);

        final textWidget = tester.widget<Text>(itemFinder);
        expect(textWidget.maxLines, 1);
        expect(textWidget.softWrap, isFalse);

        final renderParagraph = tester.renderObject<RenderParagraph>(
          itemFinder,
        );
        expect(renderParagraph.text.toPlainText(), source.label);
        expect(renderParagraph.didExceedMaxLines, isFalse);
        // Single-line text height stays compact (never wraps to 2 lines).
        expect(renderParagraph.size.height, lessThan(26));
        expect(renderParagraph.size.width, greaterThan(0));
      }

      // Selecting an option invokes onSelected and dismisses the menu.
      await tester.tap(
        find.descendant(of: items, matching: find.text('gh-proxy.com')),
      );
      await tester.pumpAndSettle();

      expect(selected, UpdateSource.ghProxy);
      expect(find.byType(MenuItemButton), findsNothing);
    },
  );

  testWidgets('ChoiceButton aligns cleanly to the right edge of the pill', (
    tester,
  ) async {
    _setViewport(tester, const Size(600, 600));
    const budgets = [0, 256, 512, 1024];

    await tester.pumpWidget(
      _host(
        SettingsGroup(
          title: '存储',
          children: [
            SettingsTile(
              label: '音频缓存上限',
              trailing: ChoiceButton<int>(
                value: 512,
                values: budgets,
                labelOf: (mb) => mb == 0 ? '关闭' : '$mb MB',
                onSelected: (_) {},
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pillRect = tester.getRect(find.byType(ChoiceButton<int>));
    await tester.tap(find.byType(ChoiceButton<int>));
    await tester.pumpAndSettle();

    final items = find.byType(MenuItemButton);
    final menuMaterial = find
        .ancestor(of: items.first, matching: find.byType(Material))
        .first;
    final menuRect = tester.getRect(menuMaterial);

    expect(menuRect.width, closeTo(196, 1.0));
    expect(menuRect.right, closeTo(pillRect.right, 1.0));
    expect(menuRect.top - pillRect.bottom, closeTo(6, 1.0));
  });

  testWidgets('ChoiceButton menu grows naturally for longer labels', (
    tester,
  ) async {
    _setViewport(tester, const Size(800, 600));
    const longLabel = 'https://custom-mirror.example.com/prefix/';
    const options = ['短选项', longLabel];
    String? selected;

    await tester.pumpWidget(
      _host(
        SettingsGroup(
          title: '测试',
          children: [
            SettingsTile(
              label: '长选项测试',
              trailing: ChoiceButton<String>(
                value: options.first,
                values: options,
                labelOf: (v) => v,
                onSelected: (v) => selected = v,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ChoiceButton<String>));
    await tester.pumpAndSettle();

    final items = find.byType(MenuItemButton);
    final longTextFinder = find.descendant(
      of: items,
      matching: find.text(longLabel),
    );
    expect(longTextFinder, findsOneWidget);

    final longParagraph = tester.renderObject<RenderParagraph>(longTextFinder);
    expect(longParagraph.size.height, lessThan(26));
    expect(longParagraph.didExceedMaxLines, isFalse);

    final menuMaterial = find
        .ancestor(of: items.first, matching: find.byType(Material))
        .first;
    final menuRect = tester.getRect(menuMaterial);
    expect(menuRect.width, greaterThan(196));

    await tester.tap(longTextFinder);
    await tester.pumpAndSettle();
    expect(selected, longLabel);
  });
}
