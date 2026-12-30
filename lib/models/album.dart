import 'json_utils.dart';
import 'song.dart';

/// An album summary or full detail loaded via OpenAPI
/// `album/detail/get/v2` + `album/song/list/get/v2`.
class Album {
  const Album({
    required this.id,
    required this.name,
    this.openId,
    this.picUrl,
    this.artists = const [],
    this.publishTime,
    this.company,
    this.description,
    this.size = 0,
    this.type,
    this.subType,
    this.alias = const [],
    this.tracks = const [],
  });

  final int id;
  final String? openId;
  final String name;
  final String? picUrl;
  final List<Artist> artists;
  final DateTime? publishTime;
  final String? company;
  final String? description;
  final int size;
  final String? type;
  final String? subType;
  final List<String> alias;
  final List<Song> tracks;

  String get artistText =>
      artists.isEmpty ? '未知歌手' : artists.map((a) => a.name).join(' / ');

  AlbumRef get ref => AlbumRef(
    id: id,
    openId: openId,
    name: name,
    picUrl: picUrl,
  );

  Album copyWith({String? openId, List<Song>? tracks, int? size}) => Album(
    id: id,
    openId: openId ?? this.openId,
    name: name,
    picUrl: picUrl,
    artists: artists,
    publishTime: publishTime,
    company: company,
    description: description,
    size: size ?? this.size,
    type: type,
    subType: subType,
    alias: alias,
    tracks: tracks ?? this.tracks,
  );

  factory Album.fromJson(Map<String, dynamic> json) {
    final origId = jsonIntOrNull(json['originalId']);
    final id = origId != null && origId > 0 ? origId : jsonInt(json['id']);
    var artists = Artist.listFrom(json['artists']);
    if (artists.isEmpty) {
      final single = jsonMap(json['artist']);
      if (single != null) artists = [Artist.fromJson(single)];
    }
    final trans = jsonText(json['transName']);
    final aliaName = jsonText(json['aliaName']);
    return Album(
      id: id,
      openId: openApiIdOf(json),
      name: jsonString(json['name']) ?? '',
      picUrl:
          jsonText(json['coverImgUrl']) ??
          jsonText(json['picUrl']) ??
          jsonText(json['blurPicUrl']) ??
          jsonText(json['coverUrl']),
      artists: artists,
      publishTime: jsonTime(json['publishTime']),
      company: jsonText(json['company']),
      description: jsonText(json['description']) ?? jsonText(json['briefDesc']),
      size: jsonInt(json['size'] ?? json['songCount'] ?? json['trackCount']),
      type: jsonText(json['type'] ?? json['genre']),
      subType: jsonText(json['subType'] ?? json['language']),
      alias: {
        ...jsonStrings(json['alias']),
        ...jsonStrings(json['transNames']),
        ?trans,
        ?aliaName,
      }.toList(growable: false),
    );
  }

  static List<Album> listFrom(Object? raw) => [
    for (final map in jsonMaps(raw))
      if (jsonInt(map['originalId'] ?? map['id']) > 0 ||
          openApiIdOf(map) != null)
        Album.fromJson(map),
  ];
}
