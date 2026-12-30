import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/config.dart';
import '../../theme/app_theme.dart';
import 'app_icon.dart';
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
  NavDestination(
    '搜索',
    AppIcons.search,
    AppIcons.searchManage,
    '/search',
  ),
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

/// Desktop / tablet sidebar. Collapses to icons when the window is narrow.
class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    required this.expanded,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  static const double _itemHeight = 48;
  static const double _itemGap = 6;

  final bool expanded;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    return AnimatedContainer(
      duration: AppMotion.emphasized,
      curve: AppMotion.enter,
      width: expanded ? 236 : 84,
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
              const SizedBox(height: 28),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SizedBox(
                  height: navDestinations.length * (_itemHeight + _itemGap),
                  child: Stack(
                    children: [
                      // Selection pill slides between items.
                      AnimatedPositioned(
                        duration: AppMotion.emphasized,
                        curve: AppMotion.enter,
                        top: selectedIndex * (_itemHeight + _itemGap),
                        left: 0,
                        right: 0,
                        height: _itemHeight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: s.lime,
                            borderRadius: BorderRadius.circular(
                              AppMetrics.radiusPill,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: s.glow,
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                        ),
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
              const SizedBox(height: 14),
            ],
          ),
        ],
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
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        boxShadow: [
          BoxShadow(color: s.glow, blurRadius: 16, offset: const Offset(0, 5)),
        ],
      ),
      child: Image.asset(
        'assets/images/logo.png',
        filterQuality: FilterQuality.medium,
      ),
    );
    if (!expanded) return Center(child: logo);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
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
        ? s.onLime
        : (_hovering ? context.colors.onSurface : s.textSecondary);

    final content = AnimatedContainer(
      duration: AppMotion.standard,
      curve: AppMotion.enter,
      height: widget.height,
      padding: EdgeInsets.symmetric(horizontal: widget.expanded ? 18 : 0),
      decoration: BoxDecoration(
        color: s.chip.withValues(alpha: !selected && _hovering ? null : 0),
        borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
      ),
      child: Row(
        mainAxisAlignment: widget.expanded
            ? MainAxisAlignment.start
            : MainAxisAlignment.center,
        children: [
          AnimatedScale(
            scale: selected ? 1.08 : 1,
            duration: AppMotion.standard,
            curve: AppMotion.pop,
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: foreground),
              duration: AppMotion.standard,
              builder: (context, color, _) => AppIcon(
                selected
                    ? widget.destination.selectedIcon
                    : widget.destination.icon,
                size: 22,
                color: color,
                strokeWidth: selected ? 2.1 : 1.65,
              ),
            ),
          ),
          if (widget.expanded) ...[
            const SizedBox(width: 14),
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: AppMotion.standard,
                style: context.text.bodyLarge!.copyWith(
                  color: foreground,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
          pressedScale: 0.96,
          semanticLabel: widget.destination.label,
          child: content,
        ),
      ),
    );
  }
}
