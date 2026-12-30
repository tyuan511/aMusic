import 'package:amusic/models/album.dart';
import 'package:amusic/models/artist.dart';
import 'package:amusic/models/discovery.dart';
import 'package:amusic/models/lyric_payload.dart';
import 'package:amusic/models/playlist.dart';
import 'package:amusic/models/song.dart';
import 'package:amusic/models/user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Song.fromJson parses OpenAPI shape with fullArtists fallback', () {
    final song = Song.fromJson({
      'originalId': 2668397359,
      'id': 'C788DA23EE19829E2CF855195FE42872',
      'name': '晴天',
      'duration': 270738,
      'artists': [],
      'fullArtists': [
        {'originalId': 6452, 'id': 'ART1', 'name': '周杰伦'},
      ],
      'album': {'originalId': 18905, 'id': 'ALB1', 'name': '叶惠美'},
      'coverImgUrl': 'http://p1.music.126.net/cover.jpg',
      'playFlag': true,
      'liked': true,
      'songFee': 8,
    });
    expect(song.id, 2668397359);
    expect(song.openId, 'C788DA23EE19829E2CF855195FE42872');
    expect(song.artists.single.name, '周杰伦');
    expect(song.artists.single.openId, 'ART1');
    expect(song.album.picUrl, 'http://p1.music.126.net/cover.jpg');
    expect(song.liked, isTrue);
    expect(song.playable, isTrue);
    expect(song.fee, SongFee.album);

    final roundTrip = Song.fromJson(song.toJson());
    expect(roundTrip.id, song.id);
    expect(roundTrip.openId, song.openId);
    expect(roundTrip.liked, isTrue);
  });

  test('Playlist.fromJson parses OpenAPI car fields', () {
    final pl = Playlist.fromJson({
      'originalId': 17461074468,
      'id': 'PL1',
      'name': '华语经典',
      'coverImgUrl': 'http://p1.music.126.net/p.jpg',
      'describe': '每一首都是经典',
      'creatorNickName': '冠军',
      'creatorAvatarUrl': 'http://p1.music.126.net/a.jpg',
      'creatorId': 'U1',
      'subed': true,
      'trackCount': 99,
      'trackUpdateTime': 1798596924228,
    });
    expect(pl.id, 17461074468);
    expect(pl.openId, 'PL1');
    expect(pl.description, '每一首都是经典');
    expect(pl.creator.nickname, '冠军');
    expect(pl.creator.openId, 'U1');
    expect(pl.subscribed, isTrue);
    expect(pl.trackCount, 99);
  });

  test('Album & ArtistDetail parse OpenAPI fields', () {
    final album = Album.fromJson({
      'originalId': 403900711,
      'id': 'AL1',
      'name': '太阳之子',
      'coverImgUrl': 'http://img',
      'aliaName': 'Children of the Sun',
      'company': '杰威尔',
      'artists': [
        {'originalId': 6452, 'id': 'A1', 'name': '周杰伦'},
      ],
    });
    expect(album.id, 403900711);
    expect(album.openId, 'AL1');
    expect(album.alias, contains('Children of the Sun'));

    final artist = ArtistDetail.fromJson({
      'originalId': 6452,
      'id': 'A1',
      'name': '周杰伦',
      'coverImgUrl': 'http://img',
      'musicSize': 591,
    });
    expect(artist.id, 6452);
    expect(artist.openId, 'A1');
    expect(artist.musicSize, 591);
  });

  test('Toplist & PlaylistCatalogue parse OpenAPI responses', () {
    final charts = Toplist.listFromCategories([
      {
        'name': '官方榜',
        'blockCode': 'OFFICIAL',
        'categoryToplists': [
          {
            'originalId': 19723756,
            'name': '飙升榜',
            'coverUrl': 'http://img',
            'playlistId': 'TL1',
            'songList': [
              {
                'originalId': 1,
                'id': 'S1',
                'name': '歌A',
                'artists': [
                  {'originalId': 2, 'id': 'A1', 'name': '歌手A'},
                ],
              },
            ],
          },
        ],
      },
    ]);
    expect(charts.single.id, 19723756);
    expect(charts.single.openId, 'TL1');
    expect(charts.single.isOfficial, isTrue);
    expect(charts.single.preview.single.name, '歌A');

    final catalogue = PlaylistCatalogue.fromOpenApiList([
      {'name': '推荐', 'category': 0},
      {'name': '华语', 'category': 0},
    ]);
    expect(catalogue.allName, '推荐');
    expect(catalogue.hot.map((c) => c.name), ['推荐', '华语']);
  });

  test('LyricPayload.fromOpenApi & parsePlayRecord', () {
    final ly = LyricPayload.fromOpenApi({
      'lyric': '[00:00.00]hello',
      'transLyric': '[00:00.00]你好',
      'noLyric': false,
    });
    expect(ly.hasLrc, isTrue);
    expect(ly.hasTranslation, isTrue);
    expect(ly.uncollected, isFalse);

    final records = parsePlayRecord([
      {
        'originalId': 10,
        'id': 'S10',
        'name': 'Song',
        'playCount': 5,
      },
    ]);
    expect(records.single.song.id, 10);
    expect(records.single.playCount, 5);
  });
}
