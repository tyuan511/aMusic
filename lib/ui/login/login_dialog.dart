import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../models/playlist.dart' show UserProfile;
import '../../services/app.dart';
import '../../services/session_service.dart';
import '../../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/island_toast.dart';
import '../widgets/kit.dart';

/// Opens the car-edition QR login dialog. Completes with `true` after a
/// successful sign in.
Future<bool> showLoginDialog(BuildContext context) async {
  final profile = await showGeneralDialog<UserProfile>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: AppMotion.emphasized,
    pageBuilder: (context, _, _) => const LoginDialog(),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: AppMotion.enter);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
  if (profile == null) return false;
  showIslandToast(
    '欢迎回来，${profile.nickname}',
    tone: IslandToastTone.success,
  );
  return true;
}

class LoginDialog extends StatelessWidget {
  const LoginDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Material(
            type: MaterialType.transparency,
            child: GlassPanel(
              radius: AppMetrics.radiusLg,
              color: s.card.withValues(alpha: 0.97),
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '扫码登录网易云音乐',
                          style: context.text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      RoundIconButton(
                        icon: AppIcons.close,
                        tooltip: '关闭',
                        size: 36,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '同步歌单、每日推荐与红心（仅支持车机扫码登录）',
                    style: context.text.bodySmall?.copyWith(
                      color: s.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  _QrPanel(
                    onDone: (profile) {
                      if (context.mounted) Navigator.of(context).pop(profile);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QrPanel extends StatefulWidget {
  const _QrPanel({required this.onDone});

  final ValueChanged<UserProfile> onDone;

  @override
  State<_QrPanel> createState() => _QrPanelState();
}

class _QrPanelState extends State<_QrPanel> {
  static _QrPanelState? _owner;

  int _generation = 0;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    _owner = this;
    final generation = ++_generation;
    final ok = await app.session.startQrLogin();
    if (!mounted || generation != _generation) return;
    final profile = app.session.value.profile;
    if (ok && profile != null) {
      _finished = true;
      widget.onDone(profile);
    }
  }

  void _refresh() {
    app.session.cancelQrLogin();
    unawaited(_start());
  }

  @override
  void dispose() {
    if (_owner == this) {
      _owner = null;
      if (!_finished) app.session.cancelQrLogin();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    return ValueListenableBuilder<QrLoginTicket>(
      valueListenable: app.session.qrTicket,
      builder: (context, ticket, _) {
        final stale =
            ticket.phase == QrPhase.expired || ticket.phase == QrPhase.error;
        return Column(
          children: [
            Center(
              child: Container(
                width: 208,
                height: 208,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppMetrics.radiusMd),
                  boxShadow: [BoxShadow(color: s.glow, blurRadius: 24)],
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedSwitcher(
                      duration: AppMotion.emphasized,
                      transitionBuilder: (child, animation) => ScaleTransition(
                        scale: Tween(begin: 0.85, end: 1.0).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: AppMotion.pop,
                          ),
                        ),
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                      child: ticket.url == null
                          ? const Center(
                              key: ValueKey('loading'),
                              child: SizedBox(
                                width: 26,
                                height: 26,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: Colors.black54,
                                ),
                              ),
                            )
                          : QrImageView(
                              key: ValueKey(ticket.url),
                              data: ticket.url!,
                              backgroundColor: Colors.white,
                              padding: EdgeInsets.zero,
                              eyeStyle: const QrEyeStyle(
                                eyeShape: QrEyeShape.circle,
                                color: Colors.black,
                              ),
                              dataModuleStyle: const QrDataModuleStyle(
                                dataModuleShape: QrDataModuleShape.circle,
                                color: Colors.black,
                              ),
                            ),
                    ),
                    AnimatedSwitcher(
                      duration: AppMotion.standard,
                      child: switch (ticket.phase) {
                        QrPhase.scanned => const _QrOverlay(
                          key: ValueKey('scanned'),
                          icon: AppIcons.phone,
                          label: '已扫描\n请在手机上确认',
                        ),
                        QrPhase.success => const _QrOverlay(
                          key: ValueKey('success'),
                          icon: AppIcons.checkCircle,
                          label: '登录成功',
                        ),
                        QrPhase.expired || QrPhase.error => _QrOverlay(
                          key: ValueKey('stale${ticket.phase}'),
                          icon: AppIcons.refresh,
                          label: ticket.phase == QrPhase.expired
                              ? '二维码已过期\n点击刷新'
                              : (ticket.message ?? '获取失败\n点击重试'),
                          onTap: _refresh,
                        ),
                        _ => const SizedBox.shrink(key: ValueKey('none')),
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            AnimatedSwitcher(
              duration: AppMotion.quick,
              child: Text(
                _status(ticket),
                key: ValueKey(ticket.phase),
                textAlign: TextAlign.center,
                style: context.text.bodySmall?.copyWith(
                  color: ticket.phase == QrPhase.error
                      ? context.colors.error
                      : s.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 10),
            AnimatedOpacity(
              duration: AppMotion.quick,
              opacity: stale ? 0 : 1,
              child: TextButton.icon(
                onPressed: stale ? null : _refresh,
                icon: const AppIcon(AppIcons.refresh, size: 16),
                label: const Text('刷新二维码'),
              ),
            ),
          ],
        );
      },
    );
  }

  String _status(QrLoginTicket ticket) => switch (ticket.phase) {
    QrPhase.idle || QrPhase.loading => '正在获取二维码…',
    QrPhase.waiting => '打开网易云音乐 App，扫一扫登录',
    QrPhase.scanned => '扫描成功，等待手机确认',
    QrPhase.success => '登录成功',
    QrPhase.expired => '二维码已过期',
    QrPhase.error => ticket.message ?? '出错了，请重试',
  };
}

class _QrOverlay extends StatelessWidget {
  const _QrOverlay({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  final AppIconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    return Pressable(
      onTap: onTap,
      pressedScale: 0.97,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(AppMetrics.radiusSm),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: s.lime, shape: BoxShape.circle),
              child: AppIcon(icon, size: 26, color: s.onLime),
            ),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.black87,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
