import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../models/playlist.dart';
import '../../models/song.dart';
import '../../router.dart';
import '../../services/app.dart';
import '../../services/local_library_service.dart';
import '../../theme/app_theme.dart';
import 'app_icon.dart';
import 'cover_image.dart';
import 'kit.dart';
import 'like_button.dart';
import 'playing_indicator.dart';
import 'song_menu.dart';

/// Widest the album column gets; it shrinks down to [_kAlbumColumnMinWidth]
/// before being dropped, so the column fades out while the window is resized
/// instead of popping out at one specific width.
const double _kAlbumColumnMaxWidth = 180;
const double _kAlbumColumnMinWidth = 104;

/// Width of the duration column.
const double _kDurationColumnWidth = 52;

/// Title space the optional columns may never eat into, so the title always
/// renders a few characters plus its tags.
const double _kMinTitleWidth = 96;

/// Width of the trailing "more" button (icon 20 + padding 8).
const double _kMoreButtonWidth = 36;

/// Width of the like button (icon 19 + 16 padding); zero when hidden.
const double _kLikeButtonWidth = 35;

/// Horizontal row padding.
const double _kRowPadding = 10 * 2;

/// Gap between the leading cover/number and the title.
const double _kLeadingGap = 14;

/// Gap in front of the album column.
const double _kAlbumGap = 12;

/// Gap in front of the like button.
const double _kTrailingGap = 6;

/// Space set aside for the quality tags (the widest pair of them plus their
/// gap). Reserved even for songs without tags so every row of a grid keeps its
/// columns aligned.
const double _kBadgeReserve = 118;

/// One row of a song list.
///
/// Cover (or track number) + title with badges + artists, an album column on
/// rows wide enough for it, duration, like and more. The row listens to
/// `player.currentSongId` only (so a track change re-tints the two affected
/// rows and position ticks never reach it); the playing indicator inside the
/// current row is the only thing bound to the play/pause state.
///
/// Every optional column is decided from the row's own width (never from the
/// window width) so the same row works inside a multi-column grid, and so a
/// resize can never leave a column in a space that cannot hold it.
class SongTile extends StatefulWidget {
  const SongTile({
    super.key,
    required this.song,
    this.onTap,
    this.index,
    this.showAlbum = false,
    this.showDuration = true,
    this.height = 64,
    this.removeFrom,
    this.onRemoved,
    this.numberLabel,
  });

  final Song song;
  final VoidCallback? onTap;

  /// Optional track number rendered instead of the cover.
  final int? index;
  final bool showAlbum;
  final bool showDuration;
  final double height;

  /// Own playlist this row belongs to: enables "从歌单删除" in the menu.
  final Playlist? removeFrom;
  final VoidCallback? onRemoved;

  /// Overrides the `index + 1` label (album rows use "1-03" style numbers).
  final String? numberLabel;

  @override
  State<SongTile> createState() => _SongTileState();
}

class _SongTileState extends State<SongTile> {
  bool _hovering = false;

  void _openMenu() => showSongMenu(
    context,
    widget.song,
    removeFrom: widget.removeFrom,
    onRemoved: widget.onRemoved,
  );

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    return LayoutBuilder(
      builder: (context, constraints) => _build(context, song, constraints),
    );
  }

  Widget _build(BuildContext context, Song song, BoxConstraints constraints) {
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : MediaQuery.sizeOf(context).width;

    final leading = (widget.height - 16).clamp(36.0, 52.0);
    final isLocal = LocalLibraryService.isLocalId(song.id);
    final like = isLocal ? 0.0 : _kLikeButtonWidth;
    final numbered = widget.index != null || widget.numberLabel != null;
    final leadingWidth = numbered ? 40.0 : leading;
    final fixed =
        _kRowPadding +
        leading +
        _kLeadingGap +
        _kTrailingGap +
        like +
        _kMoreButtonWidth;
    var free = width - fixed;

    final showDuration =
        widget.showDuration &&
        free >= _kBadgeReserve + _kMinTitleWidth + _kDurationColumnWidth;
    if (showDuration) free -= _kDurationColumnWidth;

    final albumWidth = widget.showAlbum
        ? (free - _kBadgeReserve - _kMinTitleWidth - _kAlbumGap).clamp(
            0.0,
            _kAlbumColumnMaxWidth,
          )
        : 0.0;
    final showAlbum = albumWidth >= _kAlbumColumnMinWidth;

    // Exact title column width computed once here — eliminates the nested
    // LayoutBuilder that previously ran inside every row's _Titles widget.
    final titleColumnWidth =
        width -
        _kRowPadding -
        leadingWidth -
        _kLeadingGap -
        _kTrailingGap -
        like -
        _kMoreButtonWidth -
        (showDuration ? _kDurationColumnWidth : 0.0) -
        (showAlbum ? albumWidth + _kAlbumGap : 0.0);
    final badgeWidth = SongBadge.measureWidth(context, song);
    final showBadge =
        badgeWidth > 0 && titleColumnWidth >= badgeWidth + 6 + _kMinTitleWidth;

    return ValueListenableBuilder(
      valueListenable: app.player.currentSongId,
      builder: (context, currentId, _) {
        final isCurrent = currentId != null && currentId == song.id;
        final s = context.surfaces;
        final tint = isCurrent
            ? s.lime.withValues(alpha: context.isDark ? 0.10 : 0.16)
            : (_hovering ? s.cardHover : null);
        Widget content = Padding(
          padding: const EdgeInsets.symmetric(horizontal: _kRowPadding / 2),
          child: Row(
            children: [
              _Leading(
                song: song,
                index: widget.index,
                numberLabel: widget.numberLabel,
                isCurrent: isCurrent,
                hovering: _hovering,
                size: leading,
              ),
              const SizedBox(width: _kLeadingGap),
              Expanded(
                child: _Titles(
                  song: song,
                  isCurrent: isCurrent,
                  showBadge: showBadge,
                ),
              ),
              if (showAlbum) ...[
                const SizedBox(width: _kAlbumGap),
                SizedBox(
                  width: albumWidth,
                  child: _AlbumLink(song: song),
                ),
              ],
              if (showDuration)
                SizedBox(
                  width: _kDurationColumnWidth,
                  child: Text(
                    song.duration == Duration.zero ? '' : song.duration.clock,
                    textAlign: TextAlign.right,
                    style: context.text.bodySmall?.copyWith(
                      color: s.textTertiary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              const SizedBox(width: _kTrailingGap),
              if (!isLocal) LikeButton(songId: song.id, size: 19),
              _MoreButton(onPressed: _openMenu),
            ],
          ),
        );
        if (!song.playable) {
          content = Opacity(opacity: 0.45, child: content);
        }
        return MouseRegion(
          onEnter: (_) => setState(() => _hovering = true),
          onExit: (_) => setState(() => _hovering = false),
          child: SizedBox(
            height: widget.height,
            child: DecoratedBox(
              decoration: tint == null
                  ? const BoxDecoration()
                  : BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(
                        AppMetrics.radiusMd - 4,
                      ),
                    ),
              child: Pressable(
                pressedScale: 0.985,
                onTap: widget.onTap,
                onLongPress: _openMenu,
                onSecondaryTap: _openMenu,
                child: content,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '更多操作',
      child: Pressable(
        onTap: onPressed,
        hoverScale: 1.1,
        semanticLabel: '更多操作',
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: AppIcon(
            AppIcons.moreHoriz,
            size: 20,
            color: context.surfaces.textTertiary,
          ),
        ),
      ),
    );
  }
}

class _Leading extends StatelessWidget {
  const _Leading({
    required this.song,
    required this.index,
    required this.numberLabel,
    required this.isCurrent,
    required this.hovering,
    required this.size,
  });

  final Song song;
  final int? index;
  final String? numberLabel;
  final bool isCurrent;
  final bool hovering;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final numbered = index != null || numberLabel != null;
    final showHoverPlay = !isCurrent && hovering && song.playable;

    if (numbered) {
      if (isCurrent) {
        return SizedBox(
          width: 40,
          height: size,
          child: Center(
            child: ValueListenableBuilder(
              valueListenable: app.player.playback,
              builder: (context, playback, _) => PlayingIndicator(
                size: 14,
                playing: playback.playing,
                color: s.lime,
              ),
            ),
          ),
        );
      }
      if (showHoverPlay) {
        return SizedBox(
          width: 40,
          height: size,
          child: Center(
            child: AppIcon(
              AppIcons.play,
              size: 18,
              color: context.colors.onSurface,
              filled: true,
            ),
          ),
        );
      }
      return SizedBox(
        width: 40,
        height: size,
        child: Center(
          child: Text(
            numberLabel ?? '${index! + 1}',
            maxLines: 1,
            style: context.text.bodyMedium?.copyWith(
              color: s.textTertiary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
    }

    final cover = CoverImage(
      url: song.album.picUrl,
      size: 140,
      radius: AppMetrics.radiusSm - 2,
    );
    if (!isCurrent && !showHoverPlay) {
      return SizedBox(width: size, height: size, child: cover);
    }
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          cover,
          DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0x7A000000),
              borderRadius: BorderRadius.circular(AppMetrics.radiusSm - 2),
            ),
          ),
          Center(
            child: isCurrent
                ? ValueListenableBuilder(
                    valueListenable: app.player.playback,
                    builder: (context, playback, _) => PlayingIndicator(
                      size: 14,
                      playing: playback.playing,
                      color: Colors.white,
                    ),
                  )
                : const AppIcon(
                    AppIcons.play,
                    size: 18,
                    color: Colors.white,
                    filled: true,
                  ),
          ),
        ],
      ),
    );
  }
}

class _Titles extends StatelessWidget {
  const _Titles({
    required this.song,
    required this.isCurrent,
    required this.showBadge,
  });

  final Song song;
  final bool isCurrent;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final alias = song.alias.isEmpty ? null : song.alias.first;
    final titleStyle = context.text.bodyLarge!.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w500,
      color: isCurrent ? context.colors.primary : context.colors.onSurface,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Flexible(
              child: alias != null && alias.isNotEmpty
                  ? Text.rich(
                      TextSpan(
                        text: song.name,
                        children: [
                          TextSpan(
                            text: ' ($alias)',
                            style: TextStyle(color: s.textTertiary),
                          ),
                        ],
                      ),
                      style: titleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    )
                  : Text(
                      song.name,
                      style: titleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
            if (showBadge) ...[const SizedBox(width: 6), SongBadge(song: song)],
          ],
        ),
        const SizedBox(height: 3),
        Text(
          song.artistText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.bodySmall?.copyWith(
            fontSize: 12.5,
            color: s.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _AlbumLink extends StatelessWidget {
  const _AlbumLink({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    final album = song.album;
    final text = Text(
      album.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.text.bodySmall?.copyWith(
        color: context.surfaces.textTertiary,
      ),
    );
    if (album.id <= 0) return text;
    return Align(
      alignment: Alignment.centerLeft,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => openAlbum(context, album.id, preview: album),
          child: text,
        ),
      ),
    );
  }
}
