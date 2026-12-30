import 'json_utils.dart';
import 'playlist.dart';
import 'song.dart';

/// Account profile details from OpenAPI `user/profile/get/v2` or eapi
/// `nuser/account/get`.
class UserDetail {
  const UserDetail({
    required this.id,
    required this.nickname,
    this.avatarUrl,
    this.backgroundUrl,
    this.signature,
    this.level = 0,
    this.listenSongs = 0,
    this.follows = 0,
    this.followeds = 0,
    this.vipType = 0,
    this.redVipLevel = 0,
    this.vipExpireTime,
    this.createDays,
    this.playlistCount = 0,
    this.followed = false,
  });

  final int id;
  final String nickname;
  final String? avatarUrl;
  final String? backgroundUrl;
  final String? signature;
  final int level;
  final int listenSongs;
  final int follows;
  final int followeds;
  final int vipType;
  final int redVipLevel;
  final DateTime? vipExpireTime;
  final int? createDays;
  final int playlistCount;
  final bool followed;

  UserVipInfo get vipInfo => UserVipInfo(
    vipType: vipType,
    redVipLevel: redVipLevel,
    expireTime: vipExpireTime,
  );

  bool get isVip => vipType != 0;

  String? get vipLabel => vipInfo.label;

  factory UserDetail.fromJson(Map<String, dynamic> body) {
    final profile = jsonMap(body['profile']) ?? body;
    final origId = jsonIntOrNull(profile['originalId']);
    final id = origId != null && origId > 0
        ? origId
        : jsonInt(profile['userId'] ?? profile['id']);
    final vip = UserVipInfo.fromJson(profile);
    return UserDetail(
      id: id,
      nickname: jsonString(profile['nickname'] ?? profile['nickName']) ?? '',
      avatarUrl: jsonText(profile['avatarUrl']),
      backgroundUrl: jsonText(profile['backgroundUrl']),
      signature: jsonString(profile['signature']),
      level: jsonInt(body['level'] ?? profile['level']),
      listenSongs: jsonInt(body['listenSongs']),
      follows: jsonInt(profile['follows']),
      followeds: jsonInt(profile['followeds']),
      vipType: vip.vipType,
      redVipLevel: vip.redVipLevel,
      vipExpireTime: vip.expireTime,
      createDays: jsonIntOrNull(body['createDays']),
      playlistCount: jsonInt(profile['playlistCount']),
      followed: jsonBool(profile['followed']),
    );
  }
}

/// The account's playlists split the way the library screen shows them.
class UserCollections {
  const UserCollections({
    this.liked,
    this.created = const [],
    this.collected = const [],
  });

  static const UserCollections empty = UserCollections();

  final Playlist? liked;
  final List<Playlist> created;
  final List<Playlist> collected;

  bool get isEmpty => liked == null && created.isEmpty && collected.isEmpty;

  factory UserCollections.split(List<Playlist> playlists, int uid) {
    Playlist? liked;
    final created = <Playlist>[];
    final collected = <Playlist>[];
    for (final playlist in playlists) {
      final mine =
          playlist.isMine(uid) ||
          (playlist.creatorId == 0 && !playlist.subscribed);
      if (mine && liked == null && playlist.isLikedSongs) {
        liked = playlist;
      } else if (mine) {
        created.add(playlist);
      } else {
        collected.add(playlist);
      }
    }
    return UserCollections(
      liked: liked,
      created: created,
      collected: collected,
    );
  }
}

/// One row of listening history.
typedef PlayRecordEntry = ({Song song, int playCount});

/// Parses OpenAPI `song/play/record/list` (`songListVo`) rows.
List<PlayRecordEntry> parsePlayRecord(Object? rows) => [
  for (final row in jsonMaps(rows))
    if (jsonMap(row['song']) case final song?)
      (song: Song.fromJson(song), playCount: jsonInt(row['playCount']))
    else if (jsonInt(row['originalId'] ?? row['id']) > 0)
      (song: Song.fromJson(row), playCount: jsonInt(row['playCount'])),
];
