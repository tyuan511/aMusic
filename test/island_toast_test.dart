import 'package:amusic/theme/app_theme.dart';
import 'package:amusic/ui/widgets/island_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapHost({
  required IslandToastController controller,
  Brightness brightness = Brightness.dark,
  bool lowPerformance = false,
  EdgeInsets padding = const EdgeInsets.only(top: 44),
  Size size = const Size(430, 932),
}) {
  return MediaQuery(
    data: MediaQueryData(size: size, padding: padding),
    child: MaterialApp(
      theme: AppTheme.build(brightness),
      home: LowPerformanceScope(
        enabled: lowPerformance,
        child: IslandToastHost(
          controller: controller,
          child: const Scaffold(body: Center(child: Text('Body'))),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows toast at top and auto-dismisses after duration', (
    tester,
  ) async {
    final controller = IslandToastController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrapHost(controller: controller));
    expect(find.byType(IslandToastPill), findsNothing);

    controller.show('已加入播放队列', duration: const Duration(milliseconds: 1200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('已加入播放队列'), findsOneWidget);
    final pillTop = tester.getTopLeft(find.byType(IslandToastPill)).dy;
    // Anchored near the top (below status bar padding 44 + gap).
    expect(pillTop, greaterThanOrEqualTo(50));
    expect(pillTop, lessThan(100));

    // Wait past auto-dismiss + reverse animation.
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pumpAndSettle();
    expect(find.byType(IslandToastPill), findsNothing);
  });

  testWidgets('replaces message smoothly and resets timer', (tester) async {
    final controller = IslandToastController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrapHost(controller: controller));
    controller.show('第一条消息', duration: const Duration(milliseconds: 1000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('第一条消息'), findsOneWidget);

    // Replace before first timer expires; timer must reset to the new duration.
    controller.show('第二条更长的提示消息', duration: const Duration(milliseconds: 1000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('第二条更长的提示消息'), findsOneWidget);

    // Still visible after 500 ms of the new 1000 ms timer (1200 ms total).
    expect(controller.visible, isTrue);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.byType(IslandToastPill), findsNothing);
  });

  testWidgets('invokes action callback and dismisses on action tap', (
    tester,
  ) async {
    final controller = IslandToastController();
    addTearDown(controller.dispose);
    var tapped = 0;

    await tester.pumpWidget(_wrapHost(controller: controller));
    controller.show(
      '发现新版本 2.1.0',
      duration: const Duration(seconds: 8),
      actionLabel: '查看',
      onAction: () => tapped++,
    );
    await tester.pumpAndSettle();

    expect(find.text('发现新版本 2.1.0'), findsOneWidget);
    expect(find.text('查看'), findsOneWidget);

    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();

    expect(tapped, 1);
    expect(find.byType(IslandToastPill), findsNothing);
  });

  testWidgets('dismisses cleanly on swipe up', (tester) async {
    final controller = IslandToastController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrapHost(controller: controller));
    controller.show('上滑关闭测试', duration: const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('上滑关闭测试'), findsOneWidget);

    await tester.fling(
      find.byType(IslandToastPill),
      const Offset(0, -80),
      600,
    );
    await tester.pumpAndSettle();
    expect(find.byType(IslandToastPill), findsNothing);
  });

  testWidgets('error tone uses 3s default duration and renders cleanly', (
    tester,
  ) async {
    final controller = IslandToastController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _wrapHost(controller: controller, brightness: Brightness.light),
    );
    controller.show('网络连接失败，请检查网络设置后重试', tone: IslandToastTone.error);
    await tester.pumpAndSettle();

    expect(controller.current?.duration, const Duration(seconds: 3));
    expect(find.text('网络连接失败，请检查网络设置后重试'), findsOneWidget);
    expect(tester.takeException(), isNull);

    controller.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('lowPerformance mode skips shadows and uses simple fade', (
    tester,
  ) async {
    final controller = IslandToastController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _wrapHost(controller: controller, lowPerformance: true),
    );
    controller.show('低性能模式提示', tone: IslandToastTone.success);
    await tester.pumpAndSettle();

    expect(find.text('低性能模式提示'), findsOneWidget);
    final pill = tester.widget<IslandToastPill>(find.byType(IslandToastPill));
    expect(pill.lowPerformance, isTrue);

    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(IslandToastPill),
        matching: find.byType(DecoratedBox),
      ).first,
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.boxShadow, isNull);

    controller.dismiss();
    await tester.pumpAndSettle();
  });
}
