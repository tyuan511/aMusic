import 'package:flutter/cupertino.dart' show CupertinoDynamicColor;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hugeicons/hugeicons.dart';

/// Canonical icon payload type used across the app (matches HugeIcons data).
typedef AppIconData = List<List<dynamic>>;

/// Semantic catalog of every icon used in aMusic, backed by HugeIcons
/// (`strokeRounded` style).
///
/// Centralising icon references here keeps tree-shaking effective and ensures
/// consistent visual language across mobile, tablet, and desktop surfaces.
class AppIcons {
  AppIcons._();

  // Navigation & actions
  static const AppIconData add = HugeIcons.strokeRoundedAdd01;
  static const AppIconData arrowBack = HugeIcons.strokeRoundedArrowLeft02;
  static const AppIconData check = HugeIcons.strokeRoundedTick02;
  static const AppIconData checkCircle =
      HugeIcons.strokeRoundedCheckmarkCircle02;
  static const AppIconData chevronDown = HugeIcons.strokeRoundedArrowDown01;
  static const AppIconData chevronRight = HugeIcons.strokeRoundedArrowRight01;
  static const AppIconData close = HugeIcons.strokeRoundedCancel01;
  static const AppIconData dragHandle =
      HugeIcons.strokeRoundedDragDropHorizontal;
  static const AppIconData edit = HugeIcons.strokeRoundedPencilEdit02;
  static const AppIconData home = HugeIcons.strokeRoundedHome01;
  static const AppIconData homeOutline = HugeIcons.strokeRoundedHome01;
  static const AppIconData leaderboard = HugeIcons.strokeRoundedRanking;
  static const AppIconData leaderboardOutline = HugeIcons.strokeRoundedRanking;
  static const AppIconData libraryMusic =
      HugeIcons.strokeRoundedMusicNoteSquare02;
  static const AppIconData libraryMusicOutline =
      HugeIcons.strokeRoundedMusicNoteSquare02;
  static const AppIconData menu = HugeIcons.strokeRoundedMenu01;
  static const AppIconData moreHoriz = HugeIcons.strokeRoundedMoreHorizontal;
  static const AppIconData openInNew = HugeIcons.strokeRoundedLinkSquare02;
  static const AppIconData refresh = HugeIcons.strokeRoundedRefresh;
  static const AppIconData search = HugeIcons.strokeRoundedSearch01;
  static const AppIconData searchManage = HugeIcons.strokeRoundedSearchList01;
  static const AppIconData searchOff = HugeIcons.strokeRoundedSearchRemove;
  static const AppIconData settings = HugeIcons.strokeRoundedSettings01;
  static const AppIconData settingsOutline = HugeIcons.strokeRoundedSettings01;
  static const AppIconData sort = HugeIcons.strokeRoundedSorting05;
  static const AppIconData unfoldMore = HugeIcons.strokeRoundedUnfoldMore;

  // Playback & audio
  static const AppIconData album = HugeIcons.strokeRoundedCd;
  static const AppIconData equalizer = HugeIcons.strokeRoundedSlidersVertical;
  static const AppIconData graphicEq = HugeIcons.strokeRoundedAudioWave01;
  static const AppIconData lyrics = HugeIcons.strokeRoundedQuoteDown;
  static const AppIconData musicNote = HugeIcons.strokeRoundedMusicNote03;
  static const AppIconData musicOff = HugeIcons.strokeRoundedVolumeMute02;
  static const AppIconData pause = HugeIcons.strokeRoundedPause;
  static const AppIconData play = HugeIcons.strokeRoundedPlay;
  static const AppIconData playlistAdd = HugeIcons.strokeRoundedAddToList;
  static const AppIconData playlistPlay = HugeIcons.strokeRoundedListMusic;
  static const AppIconData playlistRemove =
      HugeIcons.strokeRoundedPlaylist03;
  static const AppIconData queueMusic = HugeIcons.strokeRoundedPlaylist03;
  static const AppIconData radio = HugeIcons.strokeRoundedRadio;
  static const AppIconData repeat = HugeIcons.strokeRoundedRepeat;
  static const AppIconData repeatOne = HugeIcons.strokeRoundedRepeatOne01;
  static const AppIconData shuffle = HugeIcons.strokeRoundedShuffle;
  static const AppIconData skipNext = HugeIcons.strokeRoundedNext;
  static const AppIconData skipPrevious = HugeIcons.strokeRoundedPrevious;
  static const AppIconData speed = HugeIcons.strokeRoundedDashboardSpeed01;
  static const AppIconData volumeDown = HugeIcons.strokeRoundedVolumeLow;
  static const AppIconData volumeOff = HugeIcons.strokeRoundedVolumeOff;
  static const AppIconData volumeUp = HugeIcons.strokeRoundedVolumeHigh;

  // Social, reactions & sharing
  static const AppIconData chatBubble = HugeIcons.strokeRoundedComment01;
  static const AppIconData copy = HugeIcons.strokeRoundedCopy01;
  static const AppIconData favorite = HugeIcons.strokeRoundedFavourite;
  static const AppIconData fire = HugeIcons.strokeRoundedFire;
  static const AppIconData heartBroken = HugeIcons.strokeRoundedHeartbreak;
  static const AppIconData image = HugeIcons.strokeRoundedImage02;
  static const AppIconData link = HugeIcons.strokeRoundedLink01;
  static const AppIconData linkOff = HugeIcons.strokeRoundedUnlink02;
  static const AppIconData paste = HugeIcons.strokeRoundedClipboard;
  static const AppIconData reply = HugeIcons.strokeRoundedArrowTurnBackward;
  static const AppIconData send = HugeIcons.strokeRoundedSent;
  static const AppIconData thumbDown = HugeIcons.strokeRoundedThumbsDown;
  static const AppIconData thumbUp = HugeIcons.strokeRoundedThumbsUp;

  // Library, files & folders
  static const AppIconData createFolder = HugeIcons.strokeRoundedFolderAdd;
  static const AppIconData delete = HugeIcons.strokeRoundedDelete02;
  static const AppIconData deleteSweep = HugeIcons.strokeRoundedClean;
  static const AppIconData download = HugeIcons.strokeRoundedDownload04;
  static const AppIconData fileOpen = HugeIcons.strokeRoundedFileAudio;
  static const AppIconData folder = HugeIcons.strokeRoundedFolder01;
  static const AppIconData folderOpen = HugeIcons.strokeRoundedFolderOpen;
  static const AppIconData history = HugeIcons.strokeRoundedClock04;
  static const AppIconData inbox = HugeIcons.strokeRoundedInbox;
  static const AppIconData libraryAdd = HugeIcons.strokeRoundedAddToList;
  static const AppIconData notes = HugeIcons.strokeRoundedNote01;
  static const AppIconData radar = HugeIcons.strokeRoundedRadar01;
  static const AppIconData removeCircle = HugeIcons.strokeRoundedRemoveCircle;
  static const AppIconData storage = HugeIcons.strokeRoundedHardDrive;
  static const AppIconData today = HugeIcons.strokeRoundedCalendar03;

  // Account, security & status
  static const AppIconData bedtime = HugeIcons.strokeRoundedMoon02;
  static const AppIconData cloudOff = HugeIcons.strokeRoundedCloudOff;
  static const AppIconData errorOutline = HugeIcons.strokeRoundedAlertCircle;
  static const AppIconData exploreOff = HugeIcons.strokeRoundedCompass01;
  static const AppIconData infoOutline =
      HugeIcons.strokeRoundedInformationCircle;
  static const AppIconData installDesktop =
      HugeIcons.strokeRoundedInstallingUpdates01;
  static const AppIconData lock = HugeIcons.strokeRoundedLockPassword;
  static const AppIconData login = HugeIcons.strokeRoundedLogin03;
  static const AppIconData myLocation = HugeIcons.strokeRoundedGps01;
  static const AppIconData palette = HugeIcons.strokeRoundedPaintBoard;
  static const AppIconData person = HugeIcons.strokeRoundedUser;
  static const AppIconData phone = HugeIcons.strokeRoundedSmartPhone01;
  static const AppIconData qrCode = HugeIcons.strokeRoundedQrCode;
  static const AppIconData rocket = HugeIcons.strokeRoundedRocket01;
  static const AppIconData sms = HugeIcons.strokeRoundedMessage01;
  static const AppIconData systemUpdate =
      HugeIcons.strokeRoundedSystemUpdate01;
  static const AppIconData timerOff = HugeIcons.strokeRoundedTimerOff;
  static const AppIconData visibility = HugeIcons.strokeRoundedView;
  static const AppIconData visibilityOff = HugeIcons.strokeRoundedViewOffSlash;
  static const AppIconData wifiError = HugeIcons.strokeRoundedWifiError01;
}

/// High-performance HugeIcons renderer with static SVG caching and GPU color
/// tinting.
///
/// Unlike default `HugeIcon`, which bakes hex colors into a fresh SVG string
/// per instance, [AppIcon] caches a monochrome (`#000000`) base SVG string
/// keyed by `(identityHashCode(icon), strokeWidth, filled)` and tints it via
/// [ColorFilter.mode]. Every row in a long list shares the exact same parsed
/// vector picture in `flutter_svg`'s cache.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth = 1.75,
    this.filled = false,
    this.semanticLabel,
    this.matchTextDirection = false,
  });

  final AppIconData icon;
  final double? size;
  final Color? color;
  final double strokeWidth;

  /// Fills closed geometric silhouettes (e.g. play, pause, favorite, thumbUp).
  /// Open strokes are never filled so icons stay crisp.
  final bool filled;
  final String? semanticLabel;
  final bool matchTextDirection;

  static final RegExp _upperCase = RegExp(r'[A-Z]');
  static final Map<(int, double, bool), String> _svgCache = {};

  /// Returns the cached monochrome SVG string for [icon].
  @visibleForTesting
  static String baseSvgFor(
    AppIconData icon, {
    double strokeWidth = 1.75,
    bool filled = false,
  }) {
    final key = (identityHashCode(icon), strokeWidth, filled);
    return _svgCache.putIfAbsent(
      key,
      () => _serializeSvg(icon, strokeWidth: strokeWidth, filled: filled),
    );
  }

  /// Number of distinct base SVGs currently cached in memory.
  @visibleForTesting
  static int get cachedSvgCount => _svgCache.length;

  /// Clears the static SVG string cache (tests only).
  @visibleForTesting
  static void clearSvgCache() => _svgCache.clear();

  static bool _isClosedShape(String tagName, Map<String, dynamic> attrs) {
    if (tagName == 'circle' ||
        tagName == 'ellipse' ||
        tagName == 'rect' ||
        tagName == 'polygon') {
      return true;
    }
    if (tagName == 'path') {
      final d = attrs['d'];
      if (d is String) {
        final trimmed = d.trimRight();
        return trimmed.endsWith('Z') || trimmed.endsWith('z');
      }
    }
    return false;
  }

  static String _serializeSvg(
    AppIconData icon, {
    required double strokeWidth,
    required bool filled,
  }) {
    final buffer = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none">',
    );
    String? openGroup;

    for (final element in icon) {
      if (element.length < 2) continue;
      final tagName = element[0] as String;
      final attributes = element[1] as Map<String, dynamic>;
      final group = attributes['group'] as String?;

      if (group != openGroup) {
        if (openGroup != null) buffer.write('</g>');
        if (group != null) {
          final groupOpacity = attributes['opacity'];
          buffer.write(
            groupOpacity == null ? '<g>' : '<g opacity="$groupOpacity">',
          );
        }
        openGroup = group;
      }

      buffer.write('<$tagName');

      var hasExplicitFill = false;
      var hasExplicitStrokeWidth = false;

      for (final entry in attributes.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key == 'key' || key == 'group') continue;
        if (key == 'opacity' && group != null) continue;

        var finalValue = value.toString();
        if (key == 'stroke' && value == 'currentColor') {
          finalValue = '#000000';
        } else if (key == 'fill') {
          hasExplicitFill = true;
          if (value == 'currentColor') {
            finalValue = '#000000';
          } else if (filled &&
              value == 'none' &&
              _isClosedShape(tagName, attributes)) {
            finalValue = '#000000';
          }
        } else if (key == 'strokeWidth') {
          hasExplicitStrokeWidth = true;
          finalValue = strokeWidth.toString();
        }

        final svgAttrName = key.replaceAllMapped(
          _upperCase,
          (m) => '-${m[0]!.toLowerCase()}',
        );
        buffer.write(' $svgAttrName="$finalValue"');
      }

      if (filled && !hasExplicitFill && _isClosedShape(tagName, attributes)) {
        buffer.write(' fill="#000000"');
      }
      if (!hasExplicitStrokeWidth && attributes['stroke'] != null) {
        buffer.write(' stroke-width="$strokeWidth"');
      }

      buffer.write('/>');
    }

    if (openGroup != null) buffer.write('</g>');
    buffer.write('</svg>');
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final effectiveSize = size ?? iconTheme.size ?? 24.0;

    var effectiveColor =
        color ??
        iconTheme.color ??
        DefaultTextStyle.of(context).style.color ??
        Theme.of(context).colorScheme.onSurface;

    final iconOpacity = iconTheme.opacity ?? 1.0;
    if (iconOpacity < 1.0) {
      effectiveColor = effectiveColor.withValues(
        alpha: (effectiveColor.a * iconOpacity).clamp(0.0, 1.0),
      );
    }
    if (effectiveColor is CupertinoDynamicColor) {
      effectiveColor = CupertinoDynamicColor.resolve(effectiveColor, context);
    }

    final baseSvg = baseSvgFor(
      icon,
      strokeWidth: strokeWidth,
      filled: filled,
    );

    Widget picture = SvgPicture.string(
      baseSvg,
      width: effectiveSize,
      height: effectiveSize,
      colorFilter: ColorFilter.mode(effectiveColor, BlendMode.srcIn),
      excludeFromSemantics: semanticLabel == null,
      semanticsLabel: semanticLabel,
    );

    if (matchTextDirection) {
      final isRtl = Directionality.of(context) == TextDirection.rtl;
      picture = Transform(
        transform: Matrix4.diagonal3Values(isRtl ? -1.0 : 1.0, 1.0, 1.0),
        alignment: Alignment.center,
        transformHitTests: false,
        child: picture,
      );
    }

    // Match Flutter's Icon sizing behavior under both loose and tight parent
    // constraints (e.g. Container(width: 40, height: 40, child: AppIcon(...))).
    return SizedBox.square(
      dimension: effectiveSize,
      child: Center(
        child: SizedBox.square(dimension: effectiveSize, child: picture),
      ),
    );
  }
}
