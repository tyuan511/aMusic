import 'json_utils.dart';
import 'song.dart';

class PlaylistCreator {
  const PlaylistCreator({
    required this.id,
    required this.nickname,
    this.openId,
    this.avatarUrl,
  });

  final int id;
  final String? openId;
  final String nickname;
  final String? avatarUrl;

  factory PlaylistCreator.fromJson(Map<String, dynamic> json) =>
      PlaylistCreator(
        id: jsonInt(json['userId'] ?? json['id']),
        openId: openApiIdOf(json),
        nickname: jsonString(json['nickname']) ?? '',
        avatarUrl: jsonText(json['avatarUrl']),
      );

  Map<String, dynamic> toJson() => {
    'userId': id,
    if (openId != null) 'openId': openId,
    'nickname': nickname,
    'avatarUrl': avatarUrl,
  };
}

class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    this.openId,
    this.coverUrl,
    this.description,
    this.creator = const PlaylistCreator(id: 0, nickname: ''),
    this.trackCount = 0,
    this.playCount = 0,
    this.createTime,
    this.tags = const [],
    this.tracks = const [],
    this.isDailyRecommend = false,
    this.subscribed = false,
    this.specialType = 0,
    this.privacy = 0,
    this.trackIds = const [],
    this.subscribedCount = 0,
    this.updateTime,
    this.userId = 0,
  });

  final int id;
  final String? openId;
  final String name;
  final String? coverUrl;
  final String? description;
  final PlaylistCreator creator;
  final int trackCount;
  final int playCount;
  final DateTime? createTime;
  final List<String> tags;
  final List<Song> tracks;

  /// The synthetic "daily recommendation" entry has no real playlist id.
  final bool isDailyRecommend;

  /// The signed in account collected (subscribed to) this playlist.
  final bool subscribed;

  /// `5` is the account's "我喜欢的音乐".
  final int specialType;

  /// `10` means private, `0` public.
  final int privacy;

  final List<int> trackIds;
  final int subscribedCount;
  final DateTime? updateTime;
  final int userId;

  static const int dailyRecommendId = -1;
  static const int likedSpecialType = 5;

  int get creatorId => creator.id != 0 ? creator.id : userId;

  bool isMine(int? uid) => uid != null && uid > 0 && creatorId == uid;

  bool get isLikedSongs => specialType == likedSpecialType;

  bool get isPrivate => privacy == 10;

  Playlist copyWith({
    String? openId,
    List<Song>? tracks,
    bool? subscribed,
    String? name,
    int? privacy,
    int? trackCount,
  }) => Playlist(
    id: id,
    openId: openId ?? this.openId,
    name: name ?? this.name,
    coverUrl: coverUrl,
    description: description,
    creator: creator,
    trackCount: trackCount ?? tracks?.length ?? this.trackCount,
    playCount: playCount,
    createTime: createTime,
    tags: tags,
    tracks: tracks ?? this.tracks,
    isDailyRecommend: isDailyRecommend,
    subscribed: subscribed ?? this.subscribed,
    specialType: specialType,
    privacy: privacy ?? this.privacy,
    trackIds: trackIds,
    subscribedCount: subscribedCount,
    updateTime: updateTime,
    userId: userId,
  );

  /// Parses OpenAPI car playlist shapes (`originalId`, opaque `id`,
  /// `describe`, `creatorNickName`, `creatorAvatarUrl`, `subed`,
  /// `trackUpdateTime`) as well as legacy shapes.
  factory Playlist.fromJson(Map<String, dynamic> json) {
    final origId = jsonIntOrNull(json['originalId']);
    final id = origId != null && origId > 0 ? origId : jsonInt(json['id']);
    final cover =
        jsonText(json['coverImgUrl']) ??
        jsonText(json['picUrl']) ??
        jsonText(json['coverUrl']) ??
        jsonText(json['pic']);
    final creatorRaw = jsonMap(json['creator']);
    final creator = creatorRaw != null
        ? PlaylistCreator.fromJson(creatorRaw)
        : PlaylistCreator(
            id: jsonInt(json['userId']),
            openId: openApiIdOf(json, key: 'creatorId'),
            nickname: jsonString(json['creatorNickName']) ?? '',
            avatarUrl: jsonText(json['creatorAvatarUrl']),
          );
    return Playlist(
      id: id,
      openId: openApiIdOf(json),
      name: jsonString(json['name']) ?? jsonString(json['title']) ?? '',
      coverUrl: cover,
      description:
          jsonString(json['describe']) ??
          jsonString(json['description']) ??
          jsonString(json['copywriter']),
      creator: creator,
      trackCount: jsonInt(json['trackCount']),
      playCount: jsonInt(json['playCount'] ?? json['playcount']),
      createTime: jsonTime(json['createTime']),
      tags: jsonStrings(json['tags']),
      tracks: Song.listFrom(json['tracks']),
      subscribed: jsonBool(json['subed'] ?? json['subscribed']),
      specialType: jsonInt(json['specialType']),
      privacy: jsonInt(json['privacy']),
      trackIds: [
        for (final item in jsonMaps(json['trackIds']))
          if (jsonInt(item['id']) > 0) jsonInt(item['id']),
      ],
      subscribedCount: jsonInt(
        json['subscribedCount'] ?? json['bookCount'] ?? json['subCount'],
      ),
      updateTime: jsonTime(json['trackUpdateTime'] ?? json['updateTime']),
      userId: jsonInt(json['userId']),
    );
  }

  static List<Playlist> listFrom(Object? raw) {
    if (raw is! List) return const [];
    return jsonMaps(raw).map(Playlist.fromJson).toList(growable: false);
  }
}

/// Parsed VIP entitlement summary from OpenAPI `user/profile/get/v2`
/// (`vipDetail` / `fullVipDetail` / `redVipLevel`) or legacy `vipType`.
class UserVipInfo {
  const UserVipInfo({
    this.vipType = 0,
    this.redVipLevel = 0,
    this.expireTime,
  });

  /// Highest active VIP type code (`VipType.java`: `15` SVIP, `6` Black VIP,
  /// `13` Car VIP, `1` Music Package, `16..18` IoT VIP), or legacy `vipType`.
  final int vipType;

  /// Black-vinyl VIP level (`redVipLevel`), `0` when unknown/unranked.
  final int redVipLevel;

  /// Expiry of the primary active entitlement, when reported.
  final DateTime? expireTime;

  bool get isVip => vipType != 0;

  String? get label => switch (vipType) {
    0 => null,
    15 => '黑胶 SVIP',
    6 => '黑胶 VIP',
    13 => '车载 VIP',
    1 => '音乐包',
    16 || 17 || 18 => 'IoT VIP',
    _ => '黑胶 VIP',
  };

  /// Compact badge label for narrow surfaces such as the sidebar.
  String? get compactLabel {
    final base = label;
    if (base == null) return null;
    return redVipLevel > 0 ? '$base · V$redVipLevel' : base;
  }

  static int _priority(int type) => switch (type) {
    15 => 5, // S_VIP
    6 => 4, // BLACK_VIP
    13 => 3, // IOT_CAR_VIP
    1 => 2, // MUSIC_PACKAGE
    16 || 17 || 18 => 1, // IOT_WATCH / TV / SOUND_BOX
    _ => 0,
  };

  static int _normalizeEpochMs(int raw) {
    if (raw <= 0) return 0;
    // OpenAPI returns ms timestamps, guard against seconds just in case.
    return raw < 1000000000000 ? raw * 1000 : raw;
  }

  factory UserVipInfo.fromJson(Map<String, dynamic> json, {DateTime? now}) {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final redVipLevel = jsonInt(json['redVipLevel']);

    int bestType = 0;
    int bestPriority = -1;
    int bestExpireMs = 0;

    void consider(Map<String, dynamic> entry, {required bool requireFuture}) {
      final type = jsonInt(entry['type']);
      if (type <= 0) return;
      final expireMs = _normalizeEpochMs(jsonInt(entry['expireTime']));
      if (expireMs > 0 && expireMs <= nowMs) return;
      if (requireFuture && expireMs <= nowMs) return;
      final priority = _priority(type);
      if (priority > bestPriority ||
          (priority == bestPriority && expireMs > bestExpireMs)) {
        bestType = type;
        bestPriority = priority;
        bestExpireMs = expireMs;
      }
    }

    for (final entry in jsonMaps(json['vipDetail'])) {
      consider(entry, requireFuture: false);
    }
    for (final entry in jsonMaps(json['fullVipDetail'])) {
      consider(entry, requireFuture: true);
    }

    if (bestType > 0) {
      return UserVipInfo(
        vipType: bestType,
        redVipLevel: redVipLevel,
        expireTime: bestExpireMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(bestExpireMs)
            : null,
      );
    }

    final legacyType = jsonInt(json['vipType']);
    final cachedExpireMs = _normalizeEpochMs(jsonInt(json['vipExpireTime']));
    final activeCached =
        legacyType != 0 && (cachedExpireMs <= 0 || cachedExpireMs > nowMs);
    return UserVipInfo(
      vipType: activeCached ? legacyType : 0,
      redVipLevel: redVipLevel,
      expireTime: activeCached && cachedExpireMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(cachedExpireMs)
          : null,
    );
  }
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.nickname,
    this.openId,
    this.avatarUrl,
    this.signature,
    this.vipType = 0,
    this.redVipLevel = 0,
    this.vipExpireTime,
  });

  final int id;
  final String? openId;
  final String nickname;
  final String? avatarUrl;
  final String? signature;
  final int vipType;
  final int redVipLevel;
  final DateTime? vipExpireTime;

  UserVipInfo get vipInfo => UserVipInfo(
    vipType: vipType,
    redVipLevel: redVipLevel,
    expireTime: vipExpireTime,
  );

  bool get isVip => vipType != 0;

  String? get vipLabel => vipInfo.label;

  String? get vipCompactLabel => vipInfo.compactLabel;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final origId = jsonIntOrNull(json['originalId']);
    final id = origId != null && origId > 0
        ? origId
        : jsonInt(json['userId'] ?? json['id']);
    final vip = UserVipInfo.fromJson(json);
    return UserProfile(
      id: id,
      openId: openApiIdOf(json),
      nickname: jsonString(json['nickname'] ?? json['nickName']) ?? '',
      avatarUrl: jsonText(json['avatarUrl']),
      signature: jsonString(json['signature']),
      vipType: vip.vipType,
      redVipLevel: vip.redVipLevel,
      vipExpireTime: vip.expireTime,
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': id,
    if (openId != null) 'openId': openId,
    'nickname': nickname,
    if (avatarUrl != null) 'avatarUrl': avatarUrl,
    if (signature != null) 'signature': signature,
    'vipType': vipType,
    if (redVipLevel > 0) 'redVipLevel': redVipLevel,
    if (vipExpireTime != null)
      'vipExpireTime': vipExpireTime!.millisecondsSinceEpoch,
  };
}
