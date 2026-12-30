import 'package:amusic/theme/app_theme.dart';
import 'package:amusic/ui/settings/licenses_page.dart';
import 'package:amusic/ui/widgets/app_icon.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1024, 768)),
  child: MaterialApp(
    theme: AppTheme.build(Brightness.dark),
    home: child,
  ),
);

void main() {
  setUp(() {
    LicenseRegistry.reset();
    LicenseRegistry.addLicense(() async* {
      yield const LicenseEntryWithLineBreaks(
        <String>['zeta_audio'],
        'MIT License\n\nPermission is hereby granted, free of charge.',
      );
      yield const LicenseEntryWithLineBreaks(
        <String>['alpha_icons'],
        'Apache License 2.0\n\nLicensed under the Apache License.',
      );
      yield const LicenseEntryWithLineBreaks(
        <String>['alpha_icons'],
        'BSD 3-Clause License\n\nRedistribution and use in source and binary forms.',
      );
    });
  });

  tearDown(LicenseRegistry.reset);

  testWidgets(
    'renders sorted packages, filters by search, opens detail, and uses zero Material Icon/BackButton widgets',
    (tester) async {
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => showLicensesPage(
                    context,
                    appName: 'aMusic',
                    appVersion: '2.0.8',
                  ),
                  child: const Text('打开开源许可'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开开源许可'));
      await tester.pumpAndSettle();

      // App header and package list rendered in alphabetical order.
      expect(find.text('开源许可'), findsOneWidget);
      expect(find.text('aMusic'), findsOneWidget);
      expect(find.text('v2.0.8'), findsOneWidget);
      expect(find.text('alpha_icons'), findsOneWidget);
      expect(find.text('zeta_audio'), findsOneWidget);
      expect(find.text('2 份许可'), findsOneWidget);
      expect(find.text('1 份许可'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('alpha_icons')).dy,
        lessThan(tester.getTopLeft(find.text('zeta_audio')).dy),
      );

      // Zero Material Icon or BackButton widgets on the list screen.
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byType(CloseButton), findsNothing);
      expect(find.byType(AppIcon), findsWidgets);

      // Filter by search input.
      await tester.enterText(
        find.byKey(const ValueKey('licenses-search-field')),
        'zeta',
      );
      await tester.pumpAndSettle();
      expect(find.text('zeta_audio'), findsOneWidget);
      expect(find.text('alpha_icons'), findsNothing);

      // Clear search and verify both reappear.
      await tester.tap(find.byKey(const ValueKey('licenses-search-clear')));
      await tester.pumpAndSettle();
      expect(find.text('alpha_icons'), findsOneWidget);
      expect(find.text('zeta_audio'), findsOneWidget);

      // Tap package to open license detail screen.
      await tester.tap(find.text('alpha_icons'));
      await tester.pumpAndSettle();

      expect(find.text('alpha_icons'), findsOneWidget);
      expect(find.byType(SelectableText), findsWidgets);
      expect(find.textContaining('Apache License 2.0'), findsOneWidget);
      expect(find.textContaining('BSD 3-Clause License'), findsOneWidget);

      // Detail page also uses only AppIcon (arrowBack) and zero Material Icon/BackButton.
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byType(CloseButton), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is AppIcon && identical(w.icon, AppIcons.arrowBack),
        ),
        findsOneWidget,
      );

      // Navigate back to list.
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.text('开源许可'), findsOneWidget);
    },
  );

  testWidgets('ActionIconThemeData maps Material action icons to AppIcon', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Scaffold(
          appBar: AppBar(
            leading: const BackButtonIcon(),
            actions: const [
              CloseButtonIcon(),
              DrawerButtonIcon(),
              EndDrawerButtonIcon(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Icon), findsNothing);
    expect(find.byType(AppIcon), findsNWidgets(4));
  });
}
