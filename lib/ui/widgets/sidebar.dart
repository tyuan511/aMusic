import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/config.dart';
import '../../services/app.dart';
import '../../theme/app_theme.dart';
import '../login/login_dialog.dart';
import 'app_icon.dart';
import 'cover_image.dart';
import 'kit.dart';

class NavDestination {
  const NavDestination(this.label, this.icon, this.selectedIcon, this.location);

  final String label;
  final AppIconData icon;
  final AppIconData selectedIcon;
  final String location;
}

/// Shell destinations, in branch order (must match `shellDestinations`).
const List<NavDestination> navDestinations = [
  NavDestination('首页', AppIcons.homeOutline, AppIcons.home, '/home'),
  NavDestination(
    '排行榜',
    AppIcons.leaderboardOutline,
    AppIcons.leaderboard,
    '/charts',
  ),
  NavDestination('搜索', AppIcons.search, AppIcons.searchManage, '/search'),
  NavDestination(
    '我的音乐',
    AppIcons.libraryMusicOutline,
    AppIcons.libraryMusic,
    '/library',
  ),
  NavDestination(
    '设置',
    AppIcons.settingsOutline,
    AppIcons.settings,
    '/settings',
  ),
];

/// Desktop / tablet navigation rail. Collapses to icons when the window is
/// narrow.
///
/// The active item gets a soft accent wash and a short indicator bar on its
/// leading edge (instead of a solid accent pill), so the only solid accent on
/// screen stays the play button. The account sits at the bottom.
class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    required this.expanded,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  static const double _itemHeight = 46;
  static const double _itemGap = 4;

  final bool expanded;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    return AnimatedContainer(
      duration: AppMotion.emphasized,
      curve: AppMotion.enter,
      width: expanded ? 224 : 80,
      decoration: BoxDecoration(
        color: s.sidebar,
        border: Border(right: BorderSide(color: s.hairline)),
      ),
      child: Stack(
        children: [
          if (Platforms.isMacOS)
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 40,
              child: DragToMoveArea(child: SizedBox.expand()),
            ),
          Column(
            children: [
              // On macOS the traffic lights sit in the sidebar's top-left, so
              // the brand starts below them.
              SizedBox(
                height: Platforms.isMacOS
                    ? 44
                    : MediaQuery.paddingOf(context).top + 18,
              ),
              _Brand(expanded: expanded),
              const SizedBox(height: 26),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  height: navDestinations.length * (_itemHeight + _itemGap),
                  child: Stack(
                    children: [
                      // Selection wash slides between items.
                      AnimatedPositioned(
                        duration: AppMotion.emphasized,
                        curve: AppMotion.enter,
                        top: selectedIndex * (_itemHeight + _itemGap),
                        left: 0,
                        right: 0,
                        height: _itemHeight,
                        child: const _SelectionWash(),
                      ),
                      Column(
                        children: [
                          for (var i = 0; i < navDestinations.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: _itemGap),
                              child: _NavItem(
                                destination: navDestinations[i],
                                selected: i == selectedIndex,
                                expanded: expanded,
                                height: _itemHeight,
                                onTap: () => onDestinationSelected(i),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              _Account(
                expanded: expanded,
                onOpen: () => onDestinationSelected(navDestinations.length - 1),
              ),
              SizedBox(height: 14 + MediaQuery.paddingOf(context).bottom),
            ],
          ),
        ],
      ),
    );
  }
}

class _SelectionWash extends StatelessWidget {
  const _SelectionWash();

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.accentSoft,
        borderRadius: BorderRadius.circular(AppMetrics.radiusSm + 2),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: 3.5,
          height: 20,
          decoration: BoxDecoration(
            color: s.lime,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(3),
            ),
            boxShadow: context.lowPerformance
                ? null
                : [BoxShadow(color: s.glow, blurRadius: 10)],
          ),
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final logo = Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        boxShadow: [
          BoxShadow(color: s.glow, blurRadius: 14, offset: const Offset(0, 5)),
        ],
      ),
      child: Image.asset(
        'assets/images/logo.png',
        filterQuality: FilterQuality.medium,
      ),
    );
    if (!expanded) return Center(child: logo);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          logo,
          const SizedBox(width: 12),
          Text(
            'aMusic',
            style: context.text.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.destination,
    required this.selected,
    required this.expanded,
    required this.height,
    required this.onTap,
  });

  final NavDestination destination;
  final bool selected;
  final bool expanded;
  final double height;
  final VoidCallback onTap;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final selected = widget.selected;
    final foreground = selected
        ? context.accentInk
        : (_hovering ? context.colors.onSurface : s.textSecondary);

    final content = AnimatedContainer(
      duration: AppMotion.standard,
      curve: AppMotion.enter,
      height: widget.height,
      padding: EdgeInsets.symmetric(horizontal: widget.expanded ? 16 : 0),
      decoration: BoxDecoration(
        color: s.chip.withValues(alpha: !selected && _hovering ? 0.7 : 0),
        borderRadius: BorderRadius.circular(AppMetrics.radiusSm + 2),
      ),
      child: Row(
        mainAxisAlignment: widget.expanded
            ? MainAxisAlignment.start
            : MainAxisAlignment.center,
        children: [
          TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: foreground),
            duration: AppMotion.standard,
            builder: (context, color, _) => AppIcon(
              selected
                  ? widget.destination.selectedIcon
                  : widget.destination.icon,
              size: 21,
              color: color,
              strokeWidth: selected ? 2.0 : 1.65,
            ),
          ),
          if (widget.expanded) ...[
            const SizedBox(width: 13),
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: AppMotion.standard,
                style: context.text.bodyLarge!.copyWith(
                  color: foreground,
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
                child: Text(
                  widget.destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Tooltip(
        message: widget.expanded ? '' : widget.destination.label,
        child: Pressable(
          onTap: widget.onTap,
          pressedScale: 0.97,
          semanticLabel: widget.destination.label,
          child: content,
        ),
      ),
    );
  }
}

/// Avatar (and name when expanded) at the foot of the rail: signs in when
/// signed out, opens settings otherwise.
class _Account extends StatelessWidget {
  const _Account({required this.expanded, required this.onOpen});

  final bool expanded;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    return ValueListenableBuilder(
      valueListenable: app.session,
      builder: (context, session, _) {
        final profile = session.profile;
        final avatar = Container(
          width: 36,
          height: 36,
          padding: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(shape: BoxShape.circle, color: s.outline),
          child: profile?.avatarUrl == null
              ? CircleAvatar(
                  backgroundColor: s.chip,
                  child: AppIcon(
                    AppIcons.person,
                    size: 18,
                    color: s.textSecondary,
                  ),
                )
              : CoverImage(
                  url: profile!.avatarUrl,
                  size: 96,
                  width: 33,
                  height: 33,
                  radius: 16.5,
                ),
        );
        final title = profile == null ? '登录网易云' : profile.nickname;
        final subtitle = profile == null
            ? '同步歌单与红心'
            : (profile.vipCompactLabel ?? '已登录');
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            children: [
              Divider(color: s.hairline, height: 1),
              const SizedBox(height: 12),
              Tooltip(
                message: expanded ? '' : title,
                child: Pressable(
                  pressedScale: 0.97,
                  semanticLabel: title,
                  onTap: () =>
                      profile == null ? showLoginDialog(context) : onOpen(),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: expanded ? 6 : 0,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisAlignment: expanded
                          ? MainAxisAlignment.start
                          : MainAxisAlignment.center,
                      children: [
                        avatar,
                        if (expanded) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.bodySmall?.copyWith(
                                    color: s.textTertiary,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
