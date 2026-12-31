import 'package:amusic/audio/resolving_source.dart';
import 'package:amusic/core/config.dart';
import 'package:amusic/models/song.dart';
import 'package:flutter_test/flutter_test.dart';

Song _song({
  int id = 42,
  String name = '晴天',
  List<Artist> artists = const [Artist(id: 1, name: '周杰伦')],
  String albumName = '叶惠美',
  String? picUrl,
  Duration duration = const Duration(minutes: 4, seconds: 29),
}) => Song(
  id: id,
  name: name,
  artists: artists,
  album: AlbumRef(id: 7, name: albumName, picUrl: picUrl),
  duration: duration,
);

void main() {
  group('mediaItemFor', () {
    test(
      'resizes remote NetEase http picUrl, upgrades to https, and adds headers',
      () {
        final item = mediaItemFor(
          _song(picUrl: 'http://p3.music.126.net/abc==/109951168750495484.jpg'),
        );

        expect(
          item.artUri.toString(),
          'https://p3.music.126.net/abc==/109951168750495484.jpg?param=512y512',
        );
        expect(item.artHeaders, const {
          'User-Agent': AppConfig.userAgent,
          'Referer': 'https://music.163.com',
        });
      },
    );

    test(
      'resizes remote https picUrl and keeps non-NetEase http scheme intact',
      () {
        final httpsItem = mediaItemFor(
          _song(picUrl: 'https://p1.music.126.net/xyz==/123.jpg'),
        );
        expect(
          httpsItem.artUri.toString(),
          'https://p1.music.126.net/xyz==/123.jpg?param=512y512',
        );
        expect(httpsItem.artHeaders, isNotNull);

        final otherHttp = mediaItemFor(
          _song(picUrl: 'http://cdn.example.com/cover.jpg?v=2'),
        );
        expect(
          otherHttp.artUri.toString(),
          'http://cdn.example.com/cover.jpg?v=2&param=512y512',
        );
        expect(otherHttp.artHeaders, const {
          'User-Agent': AppConfig.userAgent,
          'Referer': 'https://music.163.com',
        });
      },
    );

    test('preserves existing param= query parameter', () {
      final item = mediaItemFor(
        _song(picUrl: 'http://p2.music.126.net/abc==/123.jpg?param=300y300'),
      );

      expect(
        item.artUri.toString(),
        'https://p2.music.126.net/abc==/123.jpg?param=300y300',
      );
      expect(item.artHeaders, isNotNull);
    });

    test('keeps local paths and file:// URIs as file URIs without param or headers', () {
      final absPath = mediaItemFor(_song(picUrl: '/tmp/cover.jpg'));
      expect(absPath.artUri, Uri.file('/tmp/cover.jpg'));
      expect(absPath.artUri?.scheme, 'file');
      expect(absPath.artUri.toString(), isNot(contains('param=')));
      expect(absPath.artHeaders, isNull);

      final fileUri = mediaItemFor(_song(picUrl: 'file:///tmp/cover.jpg'));
      expect(fileUri.artUri, Uri.parse('file:///tmp/cover.jpg'));
      expect(fileUri.artUri?.scheme, 'file');
      expect(fileUri.artUri.toString(), isNot(contains('param=')));
      expect(fileUri.artHeaders, isNull);
    });

    test('returns null artUri and artHeaders when picUrl is null or empty', () {
      final nullArt = mediaItemFor(_song(picUrl: null));
      expect(nullArt.artUri, isNull);
      expect(nullArt.artHeaders, isNull);

      final emptyArt = mediaItemFor(_song(picUrl: '   '));
      expect(emptyArt.artUri, isNull);
      expect(emptyArt.artHeaders, isNull);
    });

    test('preserves id, title, album, artist, and duration', () {
      final item = mediaItemFor(
        _song(
          id: 186016,
          name: '晴天',
          artists: const [
            Artist(id: 6452, name: '周杰伦'),
            Artist(id: 99, name: '合唱'),
          ],
          albumName: '叶惠美',
          picUrl: 'https://p3.music.126.net/a/1.jpg',
          duration: const Duration(minutes: 4, seconds: 29),
        ),
      );

      expect(item.id, '186016');
      expect(item.title, '晴天');
      expect(item.album, '叶惠美');
      expect(item.artist, '周杰伦 / 合唱');
      expect(item.duration, const Duration(minutes: 4, seconds: 29));
    });
  });
}
