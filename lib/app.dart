import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'bootstrap.dart';
import 'core/config.dart';
import 'router.dart';
import 'services/app.dart';
import 'theme/app_theme.dart';
import 'ui/settings/update_dialog.dart';
import 'ui/ui_scale.dart';
import 'ui/widgets/island_toast.dart';

class AmusicApp extends StatefulWidget {
  const AmusicApp({super.key});

  @override
  State<AmusicApp> createState() => _AmusicAppState();
}

class _AmusicAppState extends State<AmusicApp> with WidgetsBindingObserver {
  late final GoRouter _router = createRouter();
  late final ThemeData _light = AppTheme.build(Brightness.light);
  late final ThemeData _dark = AppTheme.build(Brightness.dark);

  String? _lastError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    applySystemUiMode(app.settings.value.immersive);
    app.settings.addListener(_onSettingsChanged);
    app.player.playback.addListener(_onPlaybackChanged);
    app.updates.available.addListener(_onUpdateAvailable);
  }

  /// A background check found a newer release: offer it once via an island
  /// toast action instead of interrupting with a dialog.
  void _onUpdateAvailable() {
    final release = app.updates.available.value;
    if (release == null) return;
    showIslandToast(
      '发现新版本 ${release.version}',
      tone: IslandToastTone.info,
      duration: const Duration(seconds: 8),
      actionLabel: '查看',
      onAction: () {
        final context = rootNavigatorKey.currentContext;
        if (context != null) showUpdateDialog(context, release);
      },
    );
  }

  void _onSettingsChanged() => applySystemUiMode(app.settings.value.immersive);

  /// Player failures are transient and have no owning screen, so they surface as
  /// a global island toast.
  void _onPlaybackChanged() {
    final error = app.player.playback.value.error;
    if (error == null || error == _lastError) return;
    _lastError = error;
    showIslandToast(error, tone: IslandToastTone.error);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      app.onAppPaused();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    app.settings.removeListener(_onSettingsChanged);
    app.player.playback.removeListener(_onPlaybackChanged);
    app.updates.available.removeListener(_onUpdateAvailable);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: app.settings,
      builder: (context, settings, _) {
        return MaterialApp.router(
          title: AppConfig.appName,
          debugShowCheckedModeBanner: false,
          theme: _light,
          darkTheme: _dark,
          themeMode: settings.themeMode,
          routerConfig: _router,
          builder: (context, child) => LowPerformanceScope(
            enabled: settings.lowPerformance,
            child: UiScale(
              settings: settings,
              child: _MacTitleInset(
                child: IslandToastHost(child: child ?? const SizedBox.shrink()),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// With the macOS title bar hidden the traffic lights float over the content;
/// reporting a top padding keeps every page header clear of them.
class _MacTitleInset extends StatelessWidget {
  const _MacTitleInset({required this.child});

  static const double height = 28;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!Platforms.isMacOS) return child;
    final media = MediaQuery.of(context);
    if (media.padding.top >= height) return child;
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(top: height),
        viewPadding: media.viewPadding.copyWith(top: height),
      ),
      child: child,
    );
  }
}
