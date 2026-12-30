import 'dart:io';

import 'package:amusic/data/ncm_api.dart';
import 'package:amusic/models/song.dart';
import 'package:amusic/services/api_host.dart';
import 'package:amusic/services/library_service.dart';
import 'package:amusic/services/lyric_service.dart';
import 'package:amusic/services/session_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_client.dart';

void main() {
  late ApiHost host;
  late FakeOpenApiClient client;
  late SessionService session;
  late LibraryService library;
  late Directory tempDir;
  late LyricService lyrics;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    host = ApiHost(prefs: prefs);
    client = FakeOpenApiClient(handler: (_, _) async => {'code': 200});
    host.api = NcmApi(client);
    session = SessionService(host);
    library = LibraryService(host, session);
    tempDir = await Directory.systemTemp.createTemp('amusic_lyric_test_');
    lyrics = LyricService(host, storageDirectory: () async => tempDir);
  });

  tearDown(() async {
    library.dispose();
    session.dispose();
    host.dispose();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('signOut clears session and local tokens', () async {
    host.client.setUserToken(accessToken: 'u-tok', refreshToken: 'u-ref');
    expect(host.isLoggedIn, isTrue);
    await session.signOut();
    expect(host.isLoggedIn, isFalse);
    expect(session.value.isLoggedIn, isFalse);
  });

  test('toggleLike updates optimistically and rolls back on failure', () async {
    client.handler = (_, _) async => {'code': 200, 'data': null};
    final ok = await library.toggleLike(101, openId: 'S101', like: true);
    expect(ok, isTrue);
    expect(library.isLiked(101), isTrue);

    client.handler = (_, _) async => {'code': 500, 'message': 'boom'};
    final failed = await library.toggleLike(101, openId: 'S101', like: false);
    expect(failed, isFalse);
    expect(library.isLiked(101), isTrue);
  });

  group('LyricService', () {
    test('forwards openId when loading lyrics', () async {
      client.handler = (path, biz) async {
        expect(path, '/openapi/music/basic/song/lyric/get/v2');
        expect(biz['songId'], 'OPENID101');
        return {
          'code': 200,
          'data': {'lyric': '[00:01.00]hello world'},
        };
      };

      final lyric = await lyrics.load(101, openId: 'OPENID101');
      expect(lyric.lines.map((l) => l.text), ['hello world']);
      expect(client.calls, hasLength(1));
    });

    test('does not cache empty lyric on missing openId or API error', () async {
      // First load without openId fails inside NcmApi._resolveOpenId.
      final missing = await lyrics.load(202);
      expect(missing.isEmpty, isTrue);
      expect(lyrics.peek(202), isNull);

      // Transient API error also must not poison the cache.
      client.handler = (_, _) async => {'code': 500, 'message': 'boom'};
      final failed = await lyrics.load(202, openId: 'OPENID202');
      expect(failed.isEmpty, isTrue);
      expect(lyrics.peek(202), isNull);

      // Once the API succeeds, retrying loads and caches the real lyric.
      client.handler = (_, _) async => {
        'code': 200,
        'data': {'lyric': '[00:02.00]recovered'},
      };
      final recovered = await lyrics.load(202, openId: 'OPENID202');
      expect(recovered.lines.map((l) => l.text), ['recovered']);
      expect(lyrics.peek(202)?.lines.map((l) => l.text), ['recovered']);
    });

    test('resolves remembered song openId without explicit arg', () async {
      host.api.rememberSong(
        const Song(
          id: 303,
          openId: 'OPENID303',
          name: 'Cached Song',
          artists: [],
          album: AlbumRef(id: 1, name: 'Album'),
          duration: Duration(minutes: 3),
        ),
      );
      client.handler = (_, biz) async {
        expect(biz['songId'], 'OPENID303');
        return {
          'code': 200,
          'data': {'lyric': '[00:03.00]cached song lyric'},
        };
      };

      final lyric = await lyrics.load(303);
      expect(lyric.lines.map((l) => l.text), ['cached song lyric']);
    });
  });
}
