import 'json_utils.dart';
import 'playlist.dart';
import 'song.dart';

/// One preview row of a chart from OpenAPI `toplist/category/list`.
class ToplistPreview {
  const ToplistPreview({required this.name, required this.artist});

  final String name;
  final String artist;
}

/// A chart from OpenAPI `/openapi/music/basic/toplist/category/list`.
class Toplist {
  const Toplist({
    required this.id,
    required this.name,
    this.openId,
    this.coverUrl,
    this.updateFrequency,
    this.description,
    this.preview = const [],
    this.isOfficial = false,
    this.categoryName,
    this.playCount = 0,
    this.trackCount = 0,
    this.updateTime,
  });

  final int id;
  final String? openId;
  final String name;
  final String? coverUrl;
  final String? updateFrequency;
  final String? description;
  final List<ToplistPreview> preview;
  final bool isOfficial;
  final String? categoryName;
  final int playCount;
  final int trackCount;
  final DateTime? updateTime;

  factory Toplist.fromOpenApi(
    Map<String, dynamic> json, {
    required bool isOfficial,
    String? categoryName,
  }) {
    final origId = jsonIntOrNull(json['originalId']);
    final id = origId != null && origId > 0
        ? origId
        : jsonInt(json['playlistId'] ?? json['id']);
    final previewSongs = Song.listFrom(json['songList']);
    return Toplist(
      id: id,
      openId: openApiIdOf(json, key: 'playlistId') ?? openApiIdOf(json),
      name: jsonString(json['name']) ?? '',
      coverUrl: jsonText(json['coverUrl']) ?? jsonText(json['coverImgUrl']),
      isOfficial: isOfficial,
      categoryName: categoryName,
      playCount: jsonInt(json['playCount']),
      trackCount: jsonInt(json['trackCount']),
      updateTime: jsonTime(json['trackUpdateTime'] ?? json['updateTime']),
      preview: [
        for (final song in previewSongs.take(3))
          ToplistPreview(name: song.name, artist: song.artistText),
      ],
    );
  }

  /// Parses `data.categoryToplists` from `/openapi/music/basic/toplist/category/list`.
  static List<Toplist> listFromCategories(Object? raw) {
    final result = <Toplist>[];
    for (final block in jsonMaps(raw)) {
      final blockCode = jsonString(block['blockCode']) ?? '';
      final blockName = jsonText(block['name']);
      final isOfficial = blockCode == 'OFFICIAL';
      for (final item in jsonMaps(block['categoryToplists'])) {
        final chart = Toplist.fromOpenApi(
          item,
          isOfficial: isOfficial,
          categoryName: blockName,
        );
        if (chart.id > 0 || chart.openId != null) {
          result.add(chart);
        }
      }
    }
    return result;
  }

  Playlist toPlaylist() => Playlist(
    id: id,
    openId: openId,
    name: name,
    coverUrl: coverUrl,
    description: description,
    playCount: playCount,
    trackCount: trackCount,
    updateTime: updateTime,
  );
}

/// A playlist tag from OpenAPI `/openapi/music/basic/playlist/square/tag/get`.
class PlaylistCategory {
  const PlaylistCategory({
    required this.name,
    this.group = 0,
    this.hot = false,
  });

  final String name;
  final int group;
  final bool hot;
}

class PlaylistCategoryGroup {
  const PlaylistCategoryGroup({
    required this.id,
    required this.name,
    this.categories = const [],
  });

  final int id;
  final String name;
  final List<PlaylistCategory> categories;
}

/// Wraps the tag list returned by `/openapi/music/basic/playlist/square/tag/get`.
class PlaylistCatalogue {
  const PlaylistCatalogue({this.allName = '推荐', this.groups = const []});

  final String allName;
  final List<PlaylistCategoryGroup> groups;

  List<PlaylistCategory> get hot => [
    for (final group in groups)
      for (final category in group.categories)
        if (category.hot) category,
  ];

  factory PlaylistCatalogue.fromOpenApiList(Object? raw) {
    final items = jsonMaps(raw);
    final tags = [
      for (final item in items)
        if (jsonText(item['name']) case final name?)
          PlaylistCategory(
            name: name,
            group: jsonInt(item['category']),
            hot: true,
          ),
    ];
    return PlaylistCatalogue(
      allName: tags.isNotEmpty ? tags.first.name : '推荐',
      groups: [
        if (tags.isNotEmpty)
          PlaylistCategoryGroup(id: 0, name: '分类', categories: tags),
      ],
    );
  }
}
