import 'json_utils.dart';

/// Audio quality levels accepted by the car OpenAPI endpoints (`level=`).
enum AudioLevel {
  standard('standard', '标准', 128000),
  higher('higher', '较高', 192000),
  exhigh('exhigh', '极高', 320000),
  lossless('lossless', '无损', 999000),
  hires('hires', 'Hi-Res', 1999000),
  jyeffect('jyeffect', '高清臻音', 2000000),
  sky('sky', '沉浸环绕声', 2100000),
  jymaster('jymaster', '超清母带', 2200000);

  const AudioLevel(this.value, this.label, this.bitrate);

  final String value;
  final String label;
  final int bitrate;

  static AudioLevel fromValue(String? value) => AudioLevel.values.firstWhere(
    (level) => level.value == value,
    orElse: () => AudioLevel.exhigh,
  );

  /// Tiers to try, in order, when this one has no url for the account:
  /// this level, then lossless -> exhigh -> higher -> standard (only the ones
  /// below this level).
  List<AudioLevel> get fallbackChain => [
    this,
    for (final lower in const [
      AudioLevel.lossless,
      AudioLevel.exhigh,
      AudioLevel.higher,
      AudioLevel.standard,
    ])
      if (lower.bitrate < bitrate) lower,
  ];
}

/// `fee` / `songFee` field of a track.
enum SongFee {
  free(0),
  vip(1),
  trial(4),
  album(8);

  const SongFee(this.value);

  final int value;

  static SongFee fromValue(int? value) => SongFee.values.firstWhere(
    (fee) => fee.value == value,
    orElse: () => SongFee.free,
  );

  String? get badge {
    switch (this) {
      case SongFee.vip:
        return 'VIP';
      case SongFee.album:
        return '数字专辑';
      case SongFee.trial:
        return '试听';
      case SongFee.free:
        return null;
    }
  }
}

/// Extracts the opaque OpenAPI string ID (`id` when it is non-numeric).
String? openApiIdOf(Map<String, dynamic> json, {String key = 'id'}) {
  final raw = json[key];
  if (raw is String && raw.isNotEmpty && int.tryParse(raw) == null) {
    return raw;
  }
  final explicit = json['openId'];
  if (explicit is String && explicit.isNotEmpty) return explicit;
  return null;
}

class Artist {
  const Artist({
    required this.id,
    required this.name,
    this.openId,
    this.picUrl,
    this.alias = const [],
    this.albumSize,
    this.musicSize,
  });

  final int id;
  final String? openId;
  final String name;

  /// Portrait, `null` when NetEase only has its grey placeholder.
  final String? picUrl;

  /// Alternative names (`alias` / `alia` / `trans` / `transName`).
  final List<String> alias;

  final int? albumSize;
  final int? musicSize;

  factory Artist.fromJson(Map<String, dynamic> json) {
    final trans = jsonText(json['trans']) ?? jsonText(json['transName']);
    final alias = {
      ...jsonStrings(json['alias'] ?? json['alia']),
      ...jsonStrings(json['transNames']),
      ?trans,
    }.toList(growable: false);
    final origId = jsonIntOrNull(json['originalId']);
    final id = origId != null && origId > 0 ? origId : jsonInt(json['id']);
    return Artist(
      id: id,
      openId: openApiIdOf(json),
      name: jsonString(json['name']) ?? '',
      picUrl: jsonImage([
        json['coverImgUrl'],
        json['picUrl'],
        json['avatar'],
        json['cover'],
        json['img1v1Url'],
      ]),
      alias: alias,
      albumSize: jsonIntOrNull(json['albumSize']),
      musicSize: jsonIntOrNull(json['musicSize']),
    );
  }

  static List<Artist> listFrom(Object? raw) {
    if (raw is! List) return const [];
    return jsonMaps(raw).map(Artist.fromJson).toList(growable: false);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (openId != null) 'openId': openId,
    'name': name,
    if (picUrl != null) 'picUrl': picUrl,
  };
}

class AlbumRef {
  const AlbumRef({
    required this.id,
    required this.name,
    this.openId,
    this.picUrl,
  });

  final int id;
  final String? openId;
  final String name;
  final String? picUrl;

  factory AlbumRef.fromJson(Map<String, dynamic> json) {
    final origId = jsonIntOrNull(json['originalId']);
    final id = origId != null && origId > 0 ? origId : jsonInt(json['id']);
    return AlbumRef(
      id: id,
      openId: openApiIdOf(json),
      name: json['name'] as String? ?? '',
      picUrl:
          jsonText(json['coverImgUrl']) ??
          jsonText(json['picUrl']) ??
          jsonText(json['blurPicUrl']),
    );
  }

  static AlbumRef? from(Object? raw) {
    final map = jsonMap(raw);
    return map == null ? null : AlbumRef.fromJson(map);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (openId != null) 'openId': openId,
    'name': name,
    'picUrl': picUrl,
  };
}

class Song {
  const Song({
    required this.id,
    required this.name,
    required this.artists,
    required this.album,
    required this.duration,
    this.openId,
    this.fee = SongFee.free,
    this.playable = true,
    this.maxLevel,
    this.alias = const [],
    this.liked = false,
    this.no,
    this.cd,
  });

  final int id;
  final String? openId;
  final String name;
  final List<Artist> artists;
  final AlbumRef album;
  final Duration duration;
  final SongFee fee;

  /// `false` when the track is greyed out (copyright removed).
  final bool playable;

  /// Highest quality available (`maxBrLevel`).
  final String? maxLevel;
  final List<String> alias;

  /// Whether the track is liked (`liked` field from OpenAPI or local toggle).
  final bool liked;

  /// Track number inside its album (`no`), when the payload has one.
  final int? no;

  /// Disc number (`cd`, often a string such as `"1"` or `"01"`).
  final int? cd;

  String get artistText =>
      artists.isEmpty ? '未知歌手' : artists.map((a) => a.name).join(' / ');

  String get displayTitle =>
      alias.isEmpty || alias.first.isEmpty ? name : '$name (${alias.first})';

  Song copyWith({
    String? openId,
    bool? liked,
    AlbumRef? album,
    bool? playable,
    String? maxLevel,
  }) => Song(
    id: id,
    openId: openId ?? this.openId,
    name: name,
    artists: artists,
    album: album ?? this.album,
    duration: duration,
    fee: fee,
    playable: playable ?? this.playable,
    maxLevel: maxLevel ?? this.maxLevel,
    alias: alias,
    liked: liked ?? this.liked,
    no: no,
    cd: cd,
  );

  /// Parses OpenAPI car responses (`originalId`, opaque `id`, `artists` /
  /// `fullArtists`, `album`, `coverImgUrl`, `songFee`, `playFlag`, `liked`)
  /// as well as persisted snapshots (`id`, `ar`, `al`, `dt`).
  factory Song.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic>? privilege,
  }) {
    final priv = privilege ?? jsonMap(json['privilege']);
    final origId = jsonIntOrNull(json['originalId']);
    final id = origId != null && origId > 0 ? origId : jsonInt(json['id']);

    // Artists: OpenAPI sometimes leaves `artists` empty and populates
    // `fullArtists` or flat `artistName`/`artistId`.
    var artists = Artist.listFrom(
      json['artists'] ?? json['ar'],
    );
    if (artists.isEmpty) {
      artists = Artist.listFrom(json['fullArtists']);
    }
    if (artists.isEmpty) {
      final flatName = jsonText(json['artistName']);
      if (flatName != null) {
        artists = [
          Artist(
            id: jsonInt(json['originalArtistId']),
            openId: openApiIdOf(json, key: 'artistId'),
            name: flatName,
          ),
        ];
      }
    }

    // Album: nested object (`album` / `al`) or flat (`albumName`/`albumId`).
    final coverUrl = jsonText(json['coverImgUrl']);
    var album =
        AlbumRef.from(json['album'] ?? json['al']) ??
        AlbumRef(
          id: jsonInt(json['originalAlbumId']),
          openId: openApiIdOf(json, key: 'albumId'),
          name: jsonString(json['albumName']) ?? '',
          picUrl: coverUrl,
        );
    if (album.picUrl == null && coverUrl != null) {
      album = AlbumRef(
        id: album.id,
        openId: album.openId,
        name: album.name,
        picUrl: coverUrl,
      );
    }

    final playable = _resolvePlayable(json, priv);
    final rawFee = json['songFee'] ?? json['fee'] ?? priv?['fee'];
    final fee = jsonBool(json['vipFlag']) && rawFee == null
        ? SongFee.vip
        : SongFee.fromValue(jsonIntOrNull(rawFee));

    return Song(
      id: id,
      openId: openApiIdOf(json),
      name: (json['name'] as String?) ?? '',
      artists: artists,
      album: album,
      duration: Duration(milliseconds: _durationMs(json)),
      fee: fee,
      playable: playable,
      maxLevel: jsonText(json['maxBrLevel'] ?? priv?['maxBrLevel']),
      alias: jsonStrings(json['alia'] ?? json['alias']),
      liked: jsonBool(json['liked']),
      no: _positive(json['no']),
      cd: _positive(json['cd'] ?? json['disc']),
    );
  }

  static int? _positive(Object? raw) {
    final value = jsonIntOrNull(raw);
    return value == null || value <= 0 ? null : value;
  }

  static int _durationMs(Map<String, dynamic> json) =>
      jsonInt(json['duration'] ?? json['dt'] ?? json['playTime']);

  static bool _resolvePlayable(
    Map<String, dynamic> json,
    Map<String, dynamic>? priv,
  ) {
    // OpenAPI: `noCopyrightRcmd` / `playFlag`.
    if (json.containsKey('playFlag')) {
      final canPlay = jsonBool(json['playFlag']);
      final canTrial = jsonBool(json['freeTrailFlag']);
      if (!canPlay && !canTrial) return false;
      return true;
    }
    final st = jsonIntOrNull(json['st']);
    if (st != null && st < 0) return false;
    if (priv == null) return true;
    final code = jsonIntOrNull(priv['code']);
    if (code != null && code != 0 && code != 200) return false;
    return true;
  }

  static List<Song> listFrom(
    Object? raw, {
    List<Map<String, dynamic>>? privileges,
  }) {
    if (raw is! List) return const [];
    final result = <Song>[];
    for (var i = 0; i < raw.length; i++) {
      final map = jsonMap(raw[i]);
      if (map == null) continue;
      Map<String, dynamic>? priv;
      if (privileges != null && i < privileges.length) priv = privileges[i];
      result.add(Song.fromJson(map, privilege: priv));
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (openId != null) 'openId': openId,
    'name': name,
    'ar': artists.map((a) => a.toJson()).toList(),
    'al': album.toJson(),
    'dt': duration.inMilliseconds,
    'fee': fee.value,
    'alia': alias,
    if (liked) 'liked': true,
    if (no != null) 'no': no,
    if (cd != null) 'cd': cd,
    if (maxLevel != null) 'privilege': {'maxBrLevel': maxLevel},
  };

  @override
  bool operator ==(Object other) => other is Song && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
