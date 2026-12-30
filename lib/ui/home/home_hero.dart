import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../../models/playlist.dart';
import '../../router.dart';
import '../../services/app.dart';
import '../../theme/app_theme.dart';
import '../browse_widgets/cards.dart';
import '../browse_widgets/layout.dart';
import '../browse_widgets/sheets.dart';
import '../login/login_dialog.dart';
import '../shell.dart';
import '../widgets/app_icon.dart';
import '../widgets/cover_image.dart';
import '../widgets/kit.dart';

/// Builds a hero card's play button in the colours of the surface it sits on
/// (white on the deep feature card, ink on the light bento tiles).
typedef HeroPlayBuilder = Widget Function(Color fill, Color glyph, double size);

/// One card of the home hero (carousel on phones, bento grid on wide layouts).
class HeroItem {
  const HeroItem({
    required this.title,
    required this.description,
    required this.color,
    required this.onTap,
    this.eyebrow,
    this.coverUrl,
    this.icon,
    this.play,
    this.onLike,
    this.onMore,
  });

  final String title;
  final String description;
  final String? eyebrow;

  /// Tint of the card: the deep feature card is a darkened sweep of it, a
  /// bento tile carries it as a corner glow.
  final Color color;
  final String? coverUrl;

  /// Big glyph shown instead of artwork (FM, heart mode, sign in).
  final AppIconData? icon;
  final VoidCallback onTap;

  /// Play button; `null` hides it.
  final HeroPlayBuilder? play;
  final VoidCallback? onLike;
  final VoidCallback? onMore;
}

/// Builds the hero cards: daily / FM (or a sign-in card) followed by up to
/// two featured playlists.
List<HeroItem> buildHeroItems(
  BuildContext context, {
  required bool loggedIn,
  required List<Playlist> featured,
}) {
  final s = context.surfaces;
  final now = DateTime.now();
  final items = <HeroItem>[
    if (loggedIn) ...[
      HeroItem(
        eyebrow: '${now.month} 月 ${now.day} 日 · 每日推荐',
        title: '今日专属歌单',
        description: '根据你的听歌口味生成，每天 6:00 更新',
        color: s.lavender,
        icon: AppIcons.today,
        onTap: () => openDailyRecommend(context),
        play: (fill, glyph, size) => CollectionPlayButton(
          sourceId: Playlist.dailyRecommendId,
          sourceTitle: '每日歌曲推荐',
          accent: true,
          size: size,
          color: fill,
          iconColor: glyph,
          load: () async =>
              (await app.library.playlistDetail(Playlist.dailyRecommendId))
                  .tracks,
        ),
      ),
      HeroItem(
        eyebrow: 'Personal FM',
        title: '私人漫游',
        description: '一首接一首，为你挑选可能喜欢的歌',
        color: s.peach,
        icon: AppIcons.radio,
        onTap: () => _start(context, app.player.startPersonalFm),
        play: (fill, glyph, size) => _AsyncPlayButton(
          color: fill,
          iconColor: glyph,
          size: size,
          onStart: app.player.startPersonalFm,
        ),
      ),
    ] else
      HeroItem(
        eyebrow: 'aMusic',
        title: '登录网易云音乐',
        description: '扫码登录，同步你的歌单、红心与每日推荐',
        color: s.lavender,
        icon: AppIcons.qrCode,
        onTap: () => showLoginDialog(context),
        play: (fill, glyph, size) => _AsyncPlayButton(
          color: fill,
          iconColor: glyph,
          size: size,
          icon: AppIcons.login,
          onStart: () => showLoginDialog(context),
        ),
      ),
    for (final playlist in featured.take(2))
      HeroItem(
        eyebrow: '精选歌单',
        title: playlist.name,
        description: (playlist.description ?? '').trim().isEmpty
            ? '${playlist.trackCount} 首精选好歌'
            : playlist.description!.trim(),
        color: const Color(0xFF7FD1E8),
        coverUrl: playlist.coverUrl,
        onTap: () => openPlaylist(context, playlist),
        play: (fill, glyph, size) => CollectionPlayButton(
          sourceId: playlist.id,
          sourceTitle: playlist.name,
          accent: true,
          size: size,
          color: fill,
          iconColor: glyph,
          load: () async =>
              (await app.library.playlistDetail(playlist.id)).tracks,
        ),
        onLike: loggedIn ? () => _subscribe(context, playlist) : null,
        onMore: () => openPlaylist(context, playlist),
      ),
  ];
  return items;
}

Future<void> _start(BuildContext context, Future<void> Function() start) async {
  try {
    await start();
  } on Object catch (error) {
    if (context.mounted) showToast(context, describeError(error));
  }
}

Future<void> _subscribe(BuildContext context, Playlist playlist) async {
  try {
    await app.library.subscribePlaylist(playlist.id, subscribe: true);
    if (context.mounted) showToast(context, '已收藏「${playlist.name}」');
  } on Object catch (error) {
    if (context.mounted) showToast(context, describeError(error));
  }
}

/// Round play button with a spinner while [onStart] runs.
class _AsyncPlayButton extends StatefulWidget {
  const _AsyncPlayButton({
    required this.color,
    required this.iconColor,
    required this.size,
    required this.onStart,
    this.icon = AppIcons.play,
  });

  final Color color;
  final Color iconColor;
  final double size;

  final Future<Object?> Function() onStart;
  final AppIconData icon;

  @override
  State<_AsyncPlayButton> createState() => _AsyncPlayButtonState();
}

class _AsyncPlayButtonState extends State<_AsyncPlayButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onStart();
    } on Object catch (error) {
      if (mounted) showToast(context, describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AccentPlayButton(
      playing: false,
      loading: _busy,
      size: widget.size,
      color: widget.color,
      iconColor: widget.iconColor,
      onPressed: _run,
    );
  }
}

/// The hero of the home page: a bento grid on wide layouts (one deep feature
/// card beside two light tiles, everything one tap from playing), the swipe
/// carousel on phones.
class HomeHero extends StatelessWidget {
  const HomeHero({super.key, required this.items});

  final List<HeroItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            ShellLayout.compactOf(context) || constraints.maxWidth < 720;
        return compact ? HeroCarousel(items: items) : HeroBento(items: items);
      },
    );
  }
}

/// Feature card + up to two tiles stacked on its right.
class HeroBento extends StatelessWidget {
  const HeroBento({super.key, required this.items});

  static const double height = 248;
  static const double gap = 14;

  final List<HeroItem> items;

  @override
  Widget build(BuildContext context) {
    final side = items.skip(1).take(2).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppMetrics.gutter),
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 14,
              child: EntranceItem(child: HeroCard(item: items.first)),
            ),
            if (side.isNotEmpty) ...[
              const SizedBox(width: gap),
              Expanded(
                flex: 10,
                child: Column(
                  children: [
                    for (var i = 0; i < side.length; i++) ...[
                      if (i > 0) const SizedBox(height: gap),
                      Expanded(
                        child: EntranceItem(
                          index: i + 1,
                          child: HeroTile(item: side[i]),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Horizontal carousel of big rounded hero cards; the next card peeks, the
/// artwork moves with a parallax offset and page dots animate.
class HeroCarousel extends StatefulWidget {
  const HeroCarousel({super.key, required this.items});

  final List<HeroItem> items;

  @override
  State<HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<HeroCarousel> {
  PageController? _controller;
  double _fraction = 0;
  final ValueNotifier<int> _page = ValueNotifier(0);

  @override
  void dispose() {
    _controller?.dispose();
    _page.dispose();
    super.dispose();
  }

  PageController _controllerFor(double fraction) {
    if (_controller == null || _fraction != fraction) {
      final initial = _controller?.hasClients ?? false
          ? (_controller!.page ?? 0).round()
          : 0;
      // The PageView still holds the old controller until it rebuilds.
      final old = _controller;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
      _fraction = fraction;
      _controller = PageController(
        viewportFraction: fraction,
        initialPage: initial,
      );
    }
    return _controller!;
  }

  @override
  Widget build(BuildContext context) {
    final compact = ShellLayout.compactOf(context);
    final items = widget.items;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cardWidth = compact ? width * 0.86 : 460.0;
        final fraction = (cardWidth / width).clamp(0.3, 1.0);
        final controller = _controllerFor(
          double.parse(fraction.toStringAsFixed(2)),
        );
        return Column(
          children: [
            SizedBox(
              height: compact ? 216 : 236,
              child: PageView.builder(
                controller: controller,
                padEnds: false,
                clipBehavior: Clip.none,
                itemCount: items.length,
                onPageChanged: (page) => _page.value = page,
                itemBuilder: (context, index) => Padding(
                  padding: EdgeInsets.only(
                    left: index == 0 ? AppMetrics.gutter : 7,
                    right: index == items.length - 1 ? AppMetrics.gutter : 7,
                  ),
                  child: AnimatedBuilder(
                    animation: controller,
                    builder: (context, child) {
                      var delta = 0.0;
                      if (controller.hasClients &&
                          controller.position.haveDimensions) {
                        delta = (controller.page ?? 0) - index;
                      }
                      return HeroCard(
                        item: items[index],
                        parallax: delta.clamp(-1.0, 1.0),
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            ValueListenableBuilder<int>(
              valueListenable: _page,
              builder: (context, page, _) =>
                  PageDots(count: items.length, index: page),
            ),
          ],
        );
      },
    );
  }
}

/// Animated page indicator: the active dot stretches into a pill.
class PageDots extends StatelessWidget {
  const PageDots({super.key, required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    if (count <= 1) return const SizedBox.shrink();
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: AppMotion.standard,
            curve: AppMotion.enter,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 20 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == index
                  ? context.colors.onSurface
                  : s.textTertiary.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}

/// Deep feature card: a darkened sweep of the item colour with a soft glow,
/// white type, a white play button and artwork bleeding from the right.
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.item, this.parallax = 0});

  final HeroItem item;

  /// -1 … 1 distance from the settled page; shifts the artwork.
  final double parallax;

  static const Color _night = Color(0xFF130F18);

  @override
  Widget build(BuildContext context) {
    final deep = Color.lerp(item.color, _night, 0.7)!;
    final mid = Color.lerp(item.color, _night, 0.38)!;
    const fg = Colors.white;
    final radius = BorderRadius.circular(AppMetrics.radiusLg);
    return Pressable(
      onTap: item.onTap,
      pressedScale: 0.98,
      hoverScale: 1.01,
      semanticLabel: item.title,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [deep, mid],
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.85, -0.6),
                        radius: 1.0,
                        colors: [
                          item.color.withValues(alpha: 0.55),
                          item.color.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -28 + parallax * 40,
                  top: 26,
                  bottom: -18,
                  child: Transform.rotate(
                    angle: 0.12,
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: _Artwork(item: item, fg: fg),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [deep, deep.withValues(alpha: 0)],
                        stops: const [0.36, 0.78],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 20, 18, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.eyebrow != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(
                              AppMetrics.radiusPill,
                            ),
                          ),
                          child: Text(
                            item.eyebrow!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg.withValues(alpha: 0.9),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                      FractionallySizedBox(
                        widthFactor: 0.64,
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: fg,
                            fontSize: 26,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      FractionallySizedBox(
                        widthFactor: 0.58,
                        child: Text(
                          item.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.74),
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          ?item.play?.call(
                            Colors.white,
                            const Color(0xFF14121A),
                            50,
                          ),
                          const SizedBox(width: 6),
                          if (item.onLike != null)
                            _CardIcon(
                              icon: AppIcons.favorite,
                              tooltip: '收藏',
                              color: fg,
                              onTap: item.onLike!,
                            ),
                          if (item.onMore != null)
                            _CardIcon(
                              icon: AppIcons.moreHoriz,
                              tooltip: '更多',
                              color: fg,
                              onTap: item.onMore!,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Light bento tile: optional cover, eyebrow, title, one line of description
/// and an ink play button, with the item colour as a soft corner glow.
class HeroTile extends StatelessWidget {
  const HeroTile({super.key, required this.item});

  final HeroItem item;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final radius = BorderRadius.circular(AppMetrics.radiusLg - 4);
    return Pressable(
      onTap: item.onTap,
      pressedScale: 0.98,
      hoverScale: 1.01,
      semanticLabel: item.title,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: s.card,
          borderRadius: radius,
          border: Border.all(color: s.outline),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(1.1, -1.2),
                      radius: 1.3,
                      colors: [
                        item.color.withValues(
                          alpha: context.isDark ? 0.26 : 0.32,
                        ),
                        item.color.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(
                  children: [
                    if (item.coverUrl != null) ...[
                      CoverImage(
                        url: item.coverUrl,
                        size: 200,
                        width: 64,
                        height: 64,
                        radius: AppMetrics.radiusSm + 2,
                      ),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (item.eyebrow != null)
                            Text(
                              item.eyebrow!.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: s.textTertiary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.6,
                              ),
                            ),
                          const SizedBox(height: 3),
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.titleMedium?.copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(
                              color: s.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    ?item.play?.call(
                      context.colors.onSurface,
                      context.scaffoldBackground,
                      44,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.item, required this.fg});

  final HeroItem item;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    if (item.coverUrl != null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppMetrics.radiusLg),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 28,
              offset: const Offset(-6, 12),
            ),
          ],
        ),
        child: CoverImage(
          url: item.coverUrl,
          size: 400,
          radius: AppMetrics.radiusLg,
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: Center(
        child: item.icon == null
            ? null
            : AppIcon(
                item.icon!,
                size: 104,
                strokeWidth: 1.3,
                color: fg.withValues(alpha: 0.2),
                filled: item.icon == AppIcons.favorite,
              ),
      ),
    );
  }
}

class _CardIcon extends StatelessWidget {
  const _CardIcon({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  final AppIconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Pressable(
        onTap: onTap,
        hoverScale: 1.12,
        semanticLabel: tooltip,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: AppIcon(icon, size: 21, color: color.withValues(alpha: 0.8)),
        ),
      ),
    );
  }
}
