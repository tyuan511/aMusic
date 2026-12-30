import 'json_utils.dart';
import 'song.dart';

/// Artist detail from OpenAPI `artist/detail/get/v2`.
class ArtistDetail {
  const ArtistDetail({
    required this.id,
    required this.name,
    this.openId,
    this.alias = const [],
    this.avatarUrl,
    this.coverUrl,
    this.briefDesc,
    this.musicSize = 0,
    this.albumSize = 0,
    this.mvSize = 0,
    this.followed = false,
    this.identities = const [],
  });

  final int id;
  final String? openId;
  final String name;
  final List<String> alias;
  final String? avatarUrl;
  final String? coverUrl;
  final String? briefDesc;
  final int musicSize;
  final int albumSize;
  final int mvSize;
  final bool followed;
  final List<String> identities;

  Artist get ref => Artist(
    id: id,
    openId: openId,
    name: name,
    picUrl: avatarUrl ?? coverUrl,
    alias: alias,
    albumSize: albumSize,
    musicSize: musicSize,
  );

  ArtistDetail copyWith({int? albumSize}) => ArtistDetail(
    id: id,
    openId: openId,
    name: name,
    alias: alias,
    avatarUrl: avatarUrl,
    coverUrl: coverUrl,
    briefDesc: briefDesc,
    musicSize: musicSize,
    albumSize: albumSize ?? this.albumSize,
    mvSize: mvSize,
    followed: followed,
    identities: identities,
  );

  factory ArtistDetail.fromJson(Map<String, dynamic> artist) {
    final origId = jsonIntOrNull(artist['originalId']);
    final id = origId != null && origId > 0
        ? origId
        : jsonInt(artist['id']);
    final avatar = jsonImage([
      artist['coverImgUrl'],
      artist['avatar'],
      artist['img1v1Url'],
      artist['picUrl'],
      artist['cover'],
    ]);
    final cover =
        jsonImage([
          artist['cover'],
          artist['coverImgUrl'],
          artist['picUrl'],
          artist['avatar'],
        ]) ??
        avatar;
    final identityText = jsonText(artist['identity']);
    final roles = jsonStrings(artist['roles']);
    return ArtistDetail(
      id: id,
      openId: openApiIdOf(artist),
      name: jsonString(artist['name']) ?? '',
      alias: {
        ...jsonStrings(artist['alias']),
        ...jsonStrings(artist['transNames']),
        ?jsonText(artist['transName'] ?? artist['trans']),
      }.toList(growable: false),
      avatarUrl: avatar,
      coverUrl: cover,
      briefDesc: jsonText(artist['briefDesc']),
      musicSize: jsonInt(artist['musicSize']),
      albumSize: jsonInt(artist['albumSize']),
      mvSize: jsonInt(artist['mvSize']),
      followed: jsonBool(artist['followed']),
      identities: roles.isNotEmpty
          ? roles
          : (identityText != null
                ? identityText
                      .split(RegExp('[、,，/]'))
                      .map((e) => e.trim())
                      .where((e) => e.isNotEmpty)
                      .toList(growable: false)
                : const []),
    );
  }
}

/// One titled block of an artist's biography.
class ArtistDescriptionSection {
  const ArtistDescriptionSection({required this.title, required this.text});

  final String title;
  final String text;
}

class ArtistDescription {
  const ArtistDescription({this.briefDesc, this.sections = const []});

  final String? briefDesc;
  final List<ArtistDescriptionSection> sections;

  bool get isEmpty => (briefDesc ?? '').isEmpty && sections.isEmpty;
}
