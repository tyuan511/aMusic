import 'dart:convert';

import 'package:amusic/core/errors.dart';
import 'package:amusic/data/ncm_api.dart';
import 'package:amusic/data/openapi_client.dart';
import 'package:amusic/data/openapi_config.dart';
import 'package:amusic/data/openapi_signer.dart';
import 'package:amusic/models/song.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_client.dart';

void main() {
  group('OpenApiSigner', () {
    test('buildContent sorts keys lexicographically and excludes sign', () {
      final content = OpenApiSigner.buildContent({
        'sign': 'ignored',
        'timestamp': '100',
        'appId': 'abc',
        'bizContent': '{}',
        'device': '{"os":"andrcar"}',
      });
      expect(
        content,
        'appId=abc&bizContent={}&device={"os":"andrcar"}&timestamp=100',
      );
    });

    test('throws a clear ApiException when no key is configured', () {
      final signer = OpenApiSigner(privateKeyPkcs8Base64: '');
      expect(
        () => signer.sign({'appId': 'abc'}),
        throwsA(isA<ApiException>()),
      );
    });

    test(
      'signs with PKCS#8 RSA private key and returns base64 bytes',
      () {
        final signer = OpenApiSigner();
        final sig = signer.sign({
          'appId': OpenApiConfig.appId,
          'signType': 'RSA_SHA256',
          'timestamp': '1700000000000',
          'bizContent': '{"clientId":"${OpenApiConfig.appId}"}',
          'device': '{"os":"andrcar"}',
        });
        // RSA-2048 signature is always 256 raw bytes.
        expect(base64Decode(sig), hasLength(256));
      },
      skip: !OpenApiConfig.isConfigured
          ? 'Provide --dart-define-from-file=.env.openapi to run'
          : false,
    );
  });

  group('NcmApi (pure OpenAPI)', () {
    test('QR login key and polling parse token payload', () async {
      final client = FakeOpenApiClient(
        handler: (path, biz) async {
          if (path == '/openapi/music/basic/user/oauth2/qrcodekey/get/v2') {
            expect(biz['type'], 2);
            return {
              'code': 200,
              'data': {
                'uniKey': 'uk-123',
                'qrCodeUrl': 'https://163cn.tv/test',
              },
            };
          }
          expect(path, '/openapi/music/basic/oauth2/device/login/qrcode/get');
          return {
            'code': 200,
            'data': {
              'status': 803,
              'msg': '授权登陆成功',
              'accessToken': {
                'accessToken': 'tok-1',
                'refreshToken': 'ref-1',
                'expiresTime': 1900000000000,
              },
            },
          };
        },
      );
      final api = NcmApi(client);
      final ticket = await api.loginQrKey();
      expect(ticket.key, 'uk-123');
      expect(ticket.url, 'https://163cn.tv/test');

      final res = await api.checkQrLogin(ticket.key);
      expect(res.state, QrLoginState.confirmed);
      expect(res.accessToken, 'tok-1');
      expect(res.refreshToken, 'ref-1');
      expect(res.expireTimeMs, 1900000000000);
    });

    test('songUrlWithFallback tries lower tiers and stops on 1406', () async {
      final client = FakeOpenApiClient(
        handler: (path, biz) async {
          if (path == '/openapi/music/basic/song/detail/get/v2') {
            if (biz['level'] == 'lossless') return {'code': 200, 'data': {}};
            return {
              'code': 200,
              'data': {
                'playUrl': 'http://iot102.music.126.net/test.mp3',
                'level': 'exhigh',
                'br': 320000,
                'songSize': 12345,
                'type': 'mp3',
              },
            };
          }
          return {'code': 200, 'data': {}};
        },
      );
      final api = NcmApi(client);
      final url = await api.songUrlWithFallback(
        186016,
        openId: 'SONGOPENID123',
        level: AudioLevel.lossless,
      );
      expect(url.url, 'http://iot102.music.126.net/test.mp3');
      expect(url.level, 'exhigh');
      expect(url.bitrate, 320000);
      expect(url.size, 12345);

      client.handler = (_, _) async => {'code': 1406, 'message': 'token过期'};
      expect(
        () => api.songUrlWithFallback(186016, openId: 'SONGOPENID123'),
        throwsA(isA<SessionExpiredException>()),
      );
    });

    test('playlistDetail loads metadata and paged songs', () async {
      final client = FakeOpenApiClient(
        handler: (path, biz) async {
          if (path == '/openapi/music/basic/playlist/detail/get/v2') {
            return {
              'code': 200,
              'data': {
                'originalId': 3778678,
                'id': 'PLOPENID',
                'name': '热歌榜',
                'trackCount': 2,
                'creatorNickName': '网易云音乐',
              },
            };
          }
          expect(path, '/openapi/music/basic/playlist/song/list/get/v3');
          return {
            'code': 200,
            'data': [
              {
                'originalId': 1,
                'id': 'S1',
                'name': '晴天',
                'duration': 269000,
                'artists': [
                  {'originalId': 6452, 'id': 'A1', 'name': '周杰伦'},
                ],
                'album': {'originalId': 18905, 'id': 'AL1', 'name': '叶惠美'},
                'playFlag': true,
              },
              {
                'originalId': 2,
                'id': 'S2',
                'name': '七里香',
                'duration': 299000,
                'artists': [
                  {'originalId': 6452, 'id': 'A1', 'name': '周杰伦'},
                ],
                'album': {'originalId': 18906, 'id': 'AL2', 'name': '七里香'},
                'playFlag': true,
              },
            ],
          };
        },
      );
      final api = NcmApi(client);
      final pl = await api.playlistDetail(3778678, openId: 'PLOPENID');
      expect(pl.id, 3778678);
      expect(pl.openId, 'PLOPENID');
      expect(pl.tracks, hasLength(2));
      expect(pl.tracks.first.openId, 'S1');
    });

    test('artistAlbums passes sortType and parses page.recordCount', () async {
      final client = FakeOpenApiClient(
        handler: (path, biz) async {
          expect(path, '/openapi/music/basic/artists/album/list/bytype/get/v3');
          expect(biz['sortType'], 0);
          return {
            'code': 200,
            'data': {
              'page': {'recordCount': 1},
              'records': [
                {
                  'originalId': 18905,
                  'id': 'AL1',
                  'name': '叶惠美',
                  'coverImgUrl': 'http://img',
                },
              ],
            },
          };
        },
      );
      final api = NcmApi(client);
      final page = await api.artistAlbums(6452, openId: 'A1');
      expect(page.total, 1);
      expect(page.hasMore, isFalse);
      expect(page.items.single.id, 18905);
      expect(page.items.single.openId, 'AL1');
    });

    test('like and subscribePlaylist send OpenAPI param names', () async {
      final client = FakeOpenApiClient(
        handler: (_, _) async => {'code': 200, 'data': null},
      );
      final api = NcmApi(client);
      await api.like(1, openId: 'S1', like: true);
      expect(client.calls.last.path, '/openapi/music/basic/playlist/song/like/v2');
      expect(client.calls.last.bizParams, {'songId': 'S1', 'isLike': true});

      await api.subscribePlaylist(10, openId: 'P10', subscribe: false);
      expect(client.calls.last.path, '/openapi/music/basic/playlist/unsub/v2');
      expect(client.calls.last.bizParams, {'id': 'P10'});
    });

    test('PlayUrl.fromOpenApi uses freeTrail window rather than freeTrailFlag', () {
      final vipFull = PlayUrl.fromOpenApi({
        'playUrl': 'http://iot102.music.126.net/full.flac',
        'level': 'hires',
        'br': 1850386,
        'freeTrailFlag': true,
        'freeTrail': null,
      });
      expect(vipFull, isNotNull);
      expect(vipFull!.isTrial, isFalse);

      final trial = PlayUrl.fromOpenApi({
        'playUrl': 'http://iot102.music.126.net/trial.mp3',
        'level': 'standard',
        'freeTrailFlag': true,
        'freeTrail': {'start': 0, 'end': 30},
      });
      expect(trial, isNotNull);
      expect(trial!.isTrial, isTrue);
    });

    test('songUrlWithFallback surfaces missing credential ApiException', () async {
      final client = FakeOpenApiClient(
        handler: (_, _) async => throw const ApiException(
          null,
          '缺少 OpenAPI 凭证，请使用 --dart-define-from-file=.env.openapi 或 scripts/run.sh 构建运行',
        ),
      );
      final api = NcmApi(client);
      expect(
        () => api.songUrlWithFallback(186016, openId: 'SONGOPENID123'),
        throwsA(
          isA<ApiException>().having((e) => e.message, 'message', contains('缺少 OpenAPI 凭证')),
        ),
      );
    });

    test('songUrlWithFallback recovers missing openId via search', () async {
      final client = FakeOpenApiClient(
        handler: (path, biz) async {
          if (path == '/openapi/music/basic/search/song/get/v2') {
            return {
              'code': 200,
              'data': {
                'records': [
                  {
                    'originalId': 2735912290,
                    'id': 'RECOVERED_OID',
                    'name': '等归人',
                  },
                ],
              },
            };
          }
          expect(biz['songId'], 'RECOVERED_OID');
          return {
            'code': 200,
            'data': {
              'playUrl': 'http://iot102.music.126.net/ok.flac',
              'level': 'lossless',
              'br': 878072,
            },
          };
        },
      );
      final api = NcmApi(client);
      final url = await api.songUrlWithFallback(2735912290, songName: '等归人');
      expect(url.url, 'http://iot102.music.126.net/ok.flac');
    });

    test('OpenApiTokens expiry includes 60 s safety window', () {
      final future = DateTime.now().millisecondsSinceEpoch + 120 * 1000;
      final soon = DateTime.now().millisecondsSinceEpoch + 30 * 1000;
      expect(
        OpenApiTokens(accessToken: 'a', expireTimeMs: future).isExpired,
        isFalse,
      );
      expect(
        OpenApiTokens(accessToken: 'a', expireTimeMs: soon).isExpired,
        isTrue,
      );
    });
  });
}
