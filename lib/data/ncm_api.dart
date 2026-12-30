import 'dart:async';

import '../core/errors.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/discovery.dart';
import '../models/json_utils.dart';
import '../models/lyric.dart';
import '../models/lyric_payload.dart';
import '../models/paged.dart';
import '../models/playlist.dart';
import '../models/search.dart';
import '../models/song.dart';
import '../models/user.dart';
import 'openapi_client.dart';
import 'openapi_config.dart';

/// Result of polling the OpenAPI QR login endpoint.
enum QrLoginState { waiting, scanned, confirmed, expired, riskControl, unknown }

class QrLoginResult {
  const QrLoginResult(
    this.state, {
    this.code,
    this.message,
    this.accessToken,
    this.refreshToken,
    this.expireTimeMs,
  });

  final QrLoginState state;
  final int? code;
  final String? message;
  final String? accessToken;
  final String? refreshToken;
  final int? expireTimeMs;

  static QrLoginResult fromCode(
    int? code, {
    String? message,
    String? accessToken,
    String? refreshToken,
    int? expireTimeMs,
  }) => QrLoginResult(
    switch (code) {
      800 => QrLoginState.expired,
      801 => QrLoginState.waiting,
      802 => QrLoginState.scanned,
      803 => QrLoginState.confirmed,
      8821 => QrLoginState.riskControl,
      _ => QrLoginState.unknown,
    },
    code: code,
    message: message,
    accessToken: accessToken,
    refreshToken: refreshToken,
    expireTimeMs: expireTimeMs,
  );
}

/// QR ticket returned by `/openapi/music/basic/user/oauth2/qrcodekey/get/v2`.
class QrCodeTicketData {
  const QrCodeTicketData({required this.key, required this.url});

  final String key;
  final String url;
}

/// Play url plus the quality that was actually granted.
class PlayUrl {
  const PlayUrl({
    required this.url,
    this.level,
    this.isTrial = false,
    this.bitrate = 0,
    this.size,
    this.type,
  });

  final String url;
  final String? level;
  final bool isTrial;
  final int bitrate;
  final int? size;
  final String? type;

  AudioLevel get grantedLevel => AudioLevel.fromValue(level);

  static PlayUrl? fromOpenApi(Map<String, dynamic> item) {
    final url = jsonText(item['playUrl']) ?? jsonText(item['url']);
    if (url == null) return null;
    // In the car OpenAPI, `freeTrailFlag` is true on VIP tracks even when the
    // account has full playback rights; only a populated `freeTrail` window
    // (start/end) indicates an actual trial clip (matching AudioDurationUtils).
    final freeTrail = jsonMap(item['freeTrail']);
    final trialStart = freeTrail == null ? -1 : jsonInt(freeTrail['start'], -1);
    final trialEnd = freeTrail == null ? -1 : jsonInt(freeTrail['end'], -1);
    return PlayUrl(
      url: url,
      level: jsonText(item['level']),
      isTrial: trialStart >= 0 && trialEnd > trialStart,
      bitrate: jsonInt(item['br']),
      size: jsonIntOrNull(item['songSize'] ?? item['size']),
      type: jsonText(item['type']),
    );
  }
}

/// Pure OpenAPI implementation of the NetEase Cloud Music car edition endpoints
/// (`https://openapi.music.163.com/openapi/...`).
class NcmApi {
  NcmApi(this._client);

  final OpenApiClient _client;

  OpenApiClient get client => _client;

  /// Forwarded to [OpenApiClient.onSessionExpired].
  set onSessionExpired(void Function()? callback) =>
      _client.onSessionExpired = callback;

  // In-memory maps from integer `originalId` -> opaque 32-char OpenAPI `id`.
  final Map<int, String> _songOpenIds = {};
  final Map<int, Future<String?>> _songOpenIdLookups = {};
  final Map<int, String> _playlistOpenIds = {};
  final Map<int, String> _albumOpenIds = {};
  final Map<int, String> _artistOpenIds = {};

  static const int _pageLimit = 50;

  void rememberSong(Song song) {
    final oid = song.openId;
    if (song.id > 0 && oid != null && oid.isNotEmpty) {
      _songOpenIds[song.id] = oid;
    }
    final alOid = song.album.openId;
    if (song.album.id > 0 && alOid != null && alOid.isNotEmpty) {
      _albumOpenIds[song.album.id] = alOid;
    }
    for (final artist in song.artists) {
      final aOid = artist.openId;
      if (artist.id > 0 && aOid != null && aOid.isNotEmpty) {
        _artistOpenIds[artist.id] = aOid;
      }
    }
  }

  void rememberPlaylist(Playlist playlist) {
    final oid = playlist.openId;
    if (playlist.id > 0 && oid != null && oid.isNotEmpty) {
      _playlistOpenIds[playlist.id] = oid;
    }
    for (final song in playlist.tracks) {
      rememberSong(song);
    }
  }

  void rememberAlbum(Album album) {
    final oid = album.openId;
    if (album.id > 0 && oid != null && oid.isNotEmpty) {
      _albumOpenIds[album.id] = oid;
    }
    for (final artist in album.artists) {
      final aOid = artist.openId;
      if (artist.id > 0 && aOid != null && aOid.isNotEmpty) {
        _artistOpenIds[artist.id] = aOid;
      }
    }
    for (final song in album.tracks) {
      rememberSong(song);
    }
  }

  void rememberArtist(Artist artist) {
    final oid = artist.openId;
    if (artist.id > 0 && oid != null && oid.isNotEmpty) {
      _artistOpenIds[artist.id] = oid;
    }
  }

  void rememberArtistDetail(ArtistDetail detail) {
    final oid = detail.openId;
    if (detail.id > 0 && oid != null && oid.isNotEmpty) {
      _artistOpenIds[detail.id] = oid;
    }
  }

  String _resolveOpenId(
    int id,
    String? explicit,
    Map<int, String> cache,
    String kind,
  ) {
    if (explicit != null && explicit.isNotEmpty) {
      if (id > 0) cache[id] = explicit;
      return explicit;
    }
    final cached = cache[id];
    if (cached != null && cached.isNotEmpty) return cached;
    throw ApiException(null, '缺少$kind标识，请返回列表重新进入');
  }

  /// Resolves a song's opaque OpenAPI ID, recovering legacy cached songs
  /// (saved with only numeric `originalId`) via search when [songName] is set.
  Future<String> _resolveSongOpenId(
    int id, {
    String? openId,
    String? songName,
  }) async {
    if (openId != null && openId.isNotEmpty) {
      if (id > 0) _songOpenIds[id] = openId;
      return openId;
    }
    final cached = _songOpenIds[id];
    if (cached != null && cached.isNotEmpty) return cached;
    final name = songName?.trim();
    if (id > 0 && name != null && name.isNotEmpty) {
      final recovered = await (_songOpenIdLookups[id] ??=
          _lookupSongOpenId(id, name).whenComplete(() {
            _songOpenIdLookups.remove(id);
          }));
      if (recovered != null && recovered.isNotEmpty) return recovered;
    }
    throw const ApiException(null, '缺少歌曲标识，请返回列表重新进入');
  }

  Future<String?> _lookupSongOpenId(int id, String name) async {
    try {
      final result = await searchSongs(name, limit: 10);
      for (final song in result.songs) {
        final oid = song.openId;
        if (song.id == id && oid != null && oid.isNotEmpty) {
          _songOpenIds[id] = oid;
          return oid;
        }
      }
      return null;
    } on ServerUnreachableException {
      rethrow;
    } on SessionExpiredException {
      rethrow;
    } on ApiException {
      return null;
    }
  }

  List<Song> _recordSongs(List<Song> songs) {
    for (final s in songs) {
      rememberSong(s);
    }
    return songs;
  }

  List<Playlist> _recordPlaylists(List<Playlist> playlists) {
    for (final p in playlists) {
      rememberPlaylist(p);
    }
    return playlists;
  }

  List<Album> _recordAlbums(List<Album> albums) {
    for (final a in albums) {
      rememberAlbum(a);
    }
    return albums;
  }

  List<Artist> _recordArtists(List<Artist> artists) {
    for (final a in artists) {
      rememberArtist(a);
    }
    return artists;
  }

  Future<Map<String, dynamic>> _call(
    String path,
    Map<String, dynamic> bizParams, {
    Set<int> allowedCodes = const {200},
    bool requireToken = true,
  }) async {
    final body = await _client.post(
      path,
      bizParams,
      requireToken: requireToken,
    );
    final code = jsonIntOrNull(body['code']) ?? 200;
    if (!allowedCodes.contains(code)) {
      final message = jsonText(
        body['message'] ?? body['msg'] ?? body['errmsg'],
      );
      throw ApiException.fromCode(code, message);
    }
    return body;
  }

  // ---------------------------------------------------------------- auth

  Future<QrCodeTicketData> loginQrKey({String expiredKey = ''}) async {
    final body = await _call(
      '/openapi/music/basic/user/oauth2/qrcodekey/get/v2',
      {'type': 2, 'expiredKey': expiredKey},
    );
    final data = jsonMap(body['data']);
    final key = jsonText(data?['uniKey']);
    final url = jsonText(data?['qrCodeUrl']);
    if (key == null || url == null) {
      throw const ApiException(null, '获取登录二维码失败');
    }
    return QrCodeTicketData(key: key, url: url);
  }

  Future<QrLoginResult> checkQrLogin(String key) async {
    final body = await _call(
      '/openapi/music/basic/oauth2/device/login/qrcode/get',
      {'key': key, 'clientId': OpenApiConfig.appId},
    );
    final data = jsonMap(body['data']) ?? const <String, dynamic>{};
    final status = jsonIntOrNull(data['status']);
    final msg = jsonText(data['msg']);

    String? accessToken;
    String? refreshToken;
    int? expireTimeMs;

    final rawToken = data['accessToken'];
    if (rawToken is Map) {
      accessToken = jsonText(rawToken['accessToken']);
      refreshToken = jsonText(rawToken['refreshToken']);
      final abs = jsonIntOrNull(rawToken['expiresTime']);
      final rel = jsonIntOrNull(rawToken['expireTime']);
      if (abs != null && abs > 1000000000000) {
        expireTimeMs = abs;
      } else if (rel != null && rel > 0) {
        expireTimeMs =
            rel > 1000000000000 ? rel : _client.nowMs + rel * 1000;
      }
    } else if (rawToken is String && rawToken.isNotEmpty) {
      accessToken = rawToken;
    }

    return QrLoginResult.fromCode(
      status,
      message: msg,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expireTimeMs: expireTimeMs,
    );
  }

  Future<UserProfile?> loginStatus() async {
    if (!_client.hasUserToken) return null;
    try {
      final body = await _call(
        '/openapi/music/basic/user/profile/get/v2',
        {},
        allowedCodes: const {200, 301, 1406, 1408},
      );
      final code = jsonIntOrNull(body['code']);
      if (code != 200) return null;
      final data = jsonMap(body['data']);
      if (data == null) return null;
      final parsed = UserProfile.fromJson(data);
      return parsed.id > 0 || parsed.nickname.isNotEmpty ? parsed : null;
    } on SessionExpiredException {
      return null;
    }
  }

  Future<bool> refreshToken() => _client.refreshUserToken();

  // ---------------------------------------------------------------- user

  Future<UserDetail> userDetail() async {
    final body = await _call('/openapi/music/basic/user/profile/get/v2', {});
    final data = jsonMap(body['data']) ?? const <String, dynamic>{};
    return UserDetail.fromJson(data);
  }

  /// Fetches the user's liked, created, and subscribed playlists.
  Future<UserCollections> userCollections() async {
    final results = await Future.wait([
      _call('/openapi/music/basic/playlist/star/get/v2', {})
          .then<Playlist?>((body) {
            final data = jsonMap(body['data']);
            if (data == null) return null;
            final pl = Playlist.fromJson(data);
            rememberPlaylist(pl);
            return pl;
          })
          .catchError((Object _) => null, test: (e) => e is AppException),
      _fetchPagedPlaylists('/openapi/music/basic/playlist/created/get/v2'),
      _fetchPagedPlaylists('/openapi/music/basic/playlist/subed/get/v2'),
    ]);

    final liked = results[0] as Playlist?;
    final createdAll = results[1] as List<Playlist>;
    final collected = results[2] as List<Playlist>;

    final created = [
      for (final pl in createdAll)
        if (!pl.isLikedSongs && pl.id != liked?.id) pl,
    ];
    return UserCollections(
      liked: liked ?? createdAll.where((p) => p.isLikedSongs).firstOrNull,
      created: created,
      collected: collected,
    );
  }

  Future<List<Playlist>> _fetchPagedPlaylists(String path) async {
    final result = <Playlist>[];
    final seen = <String>{};
    for (var offset = 0; offset < 2000; offset += _pageLimit) {
      final body = await _call(path, {'limit': _pageLimit, 'offset': offset});
      final data = jsonMap(body['data']);
      final page = _recordPlaylists(Playlist.listFrom(data?['records']));
      for (final pl in page) {
        final key = pl.openId ?? '${pl.id}';
        if (seen.add(key)) result.add(pl);
      }
      final total = jsonInt(data?['recordCount']);
      if (page.isEmpty || (total > 0 && result.length >= total)) break;
      if (page.length < _pageLimit) break;
    }
    return result;
  }

  Future<void> subscribePlaylist(
    int id, {
    String? openId,
    required bool subscribe,
  }) async {
    final oid = _resolveOpenId(id, openId, _playlistOpenIds, '歌单');
    await _call(
      subscribe
          ? '/openapi/music/basic/playlist/sub/v2'
          : '/openapi/music/basic/playlist/unsub/v2',
      {'id': oid},
    );
  }

  /// Recent play history from OpenAPI `/openapi/music/basic/song/play/record/list`.
  Future<List<PlayRecordEntry>> playRecord() async {
    final body = await _call('/openapi/music/basic/song/play/record/list', {
      'limit': 100,
      'offset': 0,
    });
    final data = jsonMap(body['data']);
    final entries = parsePlayRecord(data?['songListVo']);
    for (final e in entries) {
      rememberSong(e.song);
    }
    return entries;
  }

  /// Structured play report matching `PlayBiLogApi.logEnd`.
  Future<void> scrobble(
    int songId, {
    String? songOpenId,
    int? sourceId,
    int seconds = 0,
    int bitrate = 320000,
  }) async {
    final oid = _songOpenIds[songId] ?? songOpenId;
    if (oid == null || oid.isEmpty) return;
    final now = _client.nowMs;
    final startMs = now - seconds * 1000;
    await _call('/openapi/music/basic/play/data/record', {
      'action': 'play',
      'bitrate': bitrate,
      'file': 0,
      'type': 'song',
      'startLogTime': startMs,
      'id': oid,
      'time': seconds.toDouble(),
      'end': 'playend',
      'alg': '',
      'sourceId': sourceId?.toString() ?? '',
      'sourceType': sourceId != null ? 'playlist' : '',
    });
  }

  // ------------------------------------------------------------ library

  Future<Playlist> playlistDetail(int id, {String? openId}) async {
    final oid = _resolveOpenId(id, openId, _playlistOpenIds, '歌单');
    final detailBody = await _call(
      '/openapi/music/basic/playlist/detail/get/v2',
      {'playlistId': oid},
    );
    final raw = jsonMap(detailBody['data']);
    if (raw == null) throw const ApiException(null, '歌单不存在');
    final playlist = Playlist.fromJson(raw);
    rememberPlaylist(playlist);

    final tracks = await _fetchAllPlaylistSongs(oid, playlist.trackCount);
    return playlist.copyWith(
      openId: oid,
      tracks: tracks,
      trackCount: tracks.isNotEmpty ? tracks.length : playlist.trackCount,
    );
  }

  Future<List<Song>> _fetchAllPlaylistSongs(String openId, int hintCount) async {
    const batch = 100;
    final limitTotal = hintCount > 0 ? hintCount : 500;
    final tracks = <Song>[];
    final seen = <int>{};
    for (var offset = 0; offset < limitTotal && offset < 2000; offset += batch) {
      final body = await _call('/openapi/music/basic/playlist/song/list/get/v3', {
        'playlistId': openId,
        'limit': batch,
        'offset': offset,
      });
      final page = _recordSongs(Song.listFrom(body['data']));
      if (page.isEmpty) break;
      for (final s in page) {
        if (s.id == 0 || seen.add(s.id)) tracks.add(s);
      }
      if (page.length < batch) break;
    }
    return tracks;
  }

  Future<List<Song>> dailyRecommendSongs() async {
    final body = await _call('/openapi/music/basic/recommend/songlist/get/v2', {
      'limit': 30,
    });
    return _recordSongs(Song.listFrom(body['data']));
  }

  // ----------------------------------------------------------- discovery

  Future<List<Song>> personalFm() async {
    final body = await _call('/openapi/music/basic/radio/fm/get/v2', {
      'limit': 5,
      'withPlayUrl': false,
    });
    return _recordSongs(Song.listFrom(body['data']));
  }

  Future<List<Toplist>> toplists() async {
    final body = await _call('/openapi/music/basic/toplist/category/list', {});
    final data = jsonMap(body['data']);
    final lists = Toplist.listFromCategories(data?['categoryToplists']);
    for (final t in lists) {
      final oid = t.openId;
      if (t.id > 0 && oid != null && oid.isNotEmpty) {
        _playlistOpenIds[t.id] = oid;
      }
    }
    return lists;
  }

  Future<PlaylistCatalogue> playlistCategories() async {
    final body = await _call('/openapi/music/basic/playlist/square/tag/get', {});
    return PlaylistCatalogue.fromOpenApiList(body['data']);
  }

  Future<PagedList<Playlist>> topPlaylists({
    String cat = '推荐',
    int limit = 30,
    int offset = 0,
  }) async {
    final body = await _call('/openapi/music/basic/playlist/oftag/get/v2', {
      'tag': cat,
      'limit': limit,
      'offset': offset,
    });
    final data = jsonMap(body['data']);
    final items = _recordPlaylists(Playlist.listFrom(data?['records']));
    return PagedList(
      items: items,
      total: offset + items.length,
      hasMore: jsonBool(data?['hasMore']) && items.isNotEmpty,
    );
  }

  // ------------------------------------------------------------- search

  Future<List<String>> hotSearchWords({int limit = 15}) async {
    final body = await _call('/openapi/music/basic/search/charts/list/get', {});
    final items = jsonMaps(jsonMap(body['data'])?['items']);
    return [
      for (final item in items) ?jsonText(item['searchWord']),
    ].take(limit).toList(growable: false);
  }

  Future<List<String>> searchSuggest(String keywords) async {
    final text = keywords.trim();
    if (text.isEmpty) return const [];
    try {
      final body = await _call(
        '/openapi/music/basic/search/suggest/keyword/get/v2',
        {'keyword': text},
      );
      final suggests = jsonMaps(jsonMap(body['data'])?['suggests']);
      return [
        for (final item in suggests) ?jsonText(item['keyword']),
      ];
    } on AppException {
      return const [];
    }
  }

  Future<SearchSuggestions> searchSuggestions(String keywords) async {
    final words = await searchSuggest(keywords);
    return words.isEmpty
        ? SearchSuggestions.empty
        : SearchSuggestions(keywords: words);
  }

  Future<({List<Song> songs, int total})> searchSongs(
    String keywords, {
    int limit = 30,
    int offset = 0,
  }) async {
    if (keywords.trim().isEmpty) return (songs: const <Song>[], total: 0);
    final body = await _call('/openapi/music/basic/search/song/get/v2', {
      'keyword': keywords.trim(),
      'limit': limit,
      'offset': offset,
    });
    final data = jsonMap(body['data']) ?? const <String, dynamic>{};
    final songs = _recordSongs(Song.listFrom(data['records']));
    final total = jsonIntOrNull(data['recordCount']) ?? songs.length;
    return (songs: songs, total: total);
  }

  Future<SearchPage<Album>> searchAlbums(
    String keywords, {
    int limit = 30,
    int offset = 0,
  }) => _searchPage(
    '/openapi/music/basic/search/album/get/v2',
    keywords,
    limit,
    offset,
    (raw) => _recordAlbums(Album.listFrom(raw)),
  );

  Future<SearchPage<Artist>> searchArtists(
    String keywords, {
    int limit = 30,
    int offset = 0,
  }) => _searchPage(
    '/openapi/music/basic/search/artists/get/v2',
    keywords,
    limit,
    offset,
    (raw) => _recordArtists(Artist.listFrom(raw)),
  );

  Future<SearchPage<Playlist>> searchPlaylists(
    String keywords, {
    int limit = 30,
    int offset = 0,
  }) => _searchPage(
    '/openapi/music/basic/search/playlist/get/v2',
    keywords,
    limit,
    offset,
    (raw) => _recordPlaylists(Playlist.listFrom(raw)),
  );

  Future<SearchPage<T>> _searchPage<T>(
    String path,
    String keywords,
    int limit,
    int offset,
    List<T> Function(Object? raw) parse,
  ) async {
    if (keywords.trim().isEmpty) return const PagedList.empty();
    final body = await _call(path, {
      'keyword': keywords.trim(),
      'limit': limit,
      'offset': offset,
    });
    final data = jsonMap(body['data']) ?? const <String, dynamic>{};
    final items = parse(data['records']);
    final total = jsonIntOrNull(data['recordCount']) ?? items.length;
    return PagedList(
      items: items,
      total: total,
      hasMore: PagedList.moreByTotal(
        offset: offset,
        received: items.length,
        total: total,
      ),
    );
  }

  // -------------------------------------------------------------- artist

  Future<ArtistDetail> artistDetail(int id, {String? openId}) async {
    final oid = _resolveOpenId(id, openId, _artistOpenIds, '歌手');
    final body = await _call('/openapi/music/basic/artist/detail/get/v2', {
      'artistId': oid,
    });
    final data = jsonMap(body['data']);
    if (data == null) throw const ApiException(null, '歌手不存在');
    final detail = ArtistDetail.fromJson(data);
    rememberArtistDetail(detail);
    return detail;
  }

  Future<List<Song>> artistTopSongs(int id, {String? openId}) async {
    final page = await artistSongs(id, openId: openId, limit: 50, offset: 0);
    return page.items;
  }

  Future<PagedList<Song>> artistSongs(
    int id, {
    String? openId,
    String order = 'hot',
    int limit = 50,
    int offset = 0,
  }) async {
    final oid = _resolveOpenId(id, openId, _artistOpenIds, '歌手');
    final body = await _call('/openapi/music/basic/artists/song/list/get', {
      'artistId': oid,
      'order': order,
      'limit': limit,
      'offset': offset,
    });
    final items = _recordSongs(Song.listFrom(body['data']));
    return PagedList(
      items: items,
      total: offset + items.length,
      hasMore: items.length >= limit,
    );
  }

  Future<PagedList<Album>> artistAlbums(
    int id, {
    String? openId,
    int limit = 30,
    int offset = 0,
    int sortType = 0,
  }) async {
    final oid = _resolveOpenId(id, openId, _artistOpenIds, '歌手');
    final body = await _call(
      '/openapi/music/basic/artists/album/list/bytype/get/v3',
      {
        'artistId': oid,
        'limit': limit,
        'offset': offset,
        'sortType': sortType,
      },
    );
    final data = jsonMap(body['data']) ?? const <String, dynamic>{};
    final items = _recordAlbums(Album.listFrom(data['records']));
    final page = jsonMap(data['page']);
    final total = jsonIntOrNull(page?['recordCount']) ?? items.length;
    return PagedList(
      items: items,
      total: total,
      hasMore: PagedList.moreByTotal(
        offset: offset,
        received: items.length,
        total: total,
      ),
    );
  }

  // --------------------------------------------------------------- album

  Future<Album> albumDetail(int id, {String? openId}) async {
    final oid = _resolveOpenId(id, openId, _albumOpenIds, '专辑');
    final results = await Future.wait([
      _call('/openapi/music/basic/album/detail/get/v2', {'albumId': oid}),
      _call('/openapi/music/basic/album/song/list/get/v2', {
        'albumId': oid,
        'limit': 200,
        'offset': 0,
      }),
    ]);
    final detailData = jsonMap(results[0]['data']);
    if (detailData == null) throw const ApiException(null, '专辑不存在');
    final album = Album.fromJson(detailData);
    final ref = album.ref;
    final rawSongs = _recordSongs(Song.listFrom(results[1]['data']));
    final tracks = [
      for (final song in rawSongs)
        song.album.picUrl == null || song.album.id == 0
            ? song.copyWith(album: ref)
            : song,
    ];
    final full = album.copyWith(
      openId: oid,
      tracks: tracks,
      size: tracks.isNotEmpty ? tracks.length : album.size,
    );
    rememberAlbum(full);
    return full;
  }

  // ---------------------------------------------------------- playback

  /// Resolves a playable URL via the car APK's single-step
  /// `/openapi/music/basic/song/detail/get/v2` (`withUrl: true`), falling
  /// back to `/openapi/music/basic/song/playurl/get/v2` if needed.
  Future<PlayUrl> songUrl(
    int id, {
    String? openId,
    String? songName,
    AudioLevel level = AudioLevel.exhigh,
  }) async {
    final oid = await _resolveSongOpenId(
      id,
      openId: openId,
      songName: songName,
    );
    final detailBody = await _call('/openapi/music/basic/song/detail/get/v2', {
      'songId': oid,
      'withUrl': true,
      'level': level.value,
    });
    final data = jsonMap(detailBody['data']);
    final fromDetail = data == null ? null : PlayUrl.fromOpenApi(data);
    if (fromDetail != null) return fromDetail;

    final urlBody = await _call('/openapi/music/basic/song/playurl/get/v2', {
      'songId': oid,
      'level': level.value,
    });
    final urlData = jsonMap(urlBody['data']);
    final fromUrl = urlData == null ? null : PlayUrl.fromOpenApi(urlData);
    if (fromUrl == null) {
      throw const SongUnavailableException('歌曲不可播放（版权或会员限制）');
    }
    return fromUrl;
  }

  /// Tries [level] then every lower tier in [AudioLevel.fallbackChain].
  Future<PlayUrl> songUrlWithFallback(
    int id, {
    String? openId,
    String? songName,
    AudioLevel level = AudioLevel.exhigh,
  }) async {
    final oid = await _resolveSongOpenId(
      id,
      openId: openId,
      songName: songName,
    );
    ApiException? lastError;
    for (final candidate in level.fallbackChain) {
      try {
        return await songUrl(id, openId: oid, level: candidate);
      } on SongUnavailableException {
        continue;
      } on ServerUnreachableException {
        rethrow;
      } on SessionExpiredException {
        rethrow;
      } on RiskControlException {
        rethrow;
      } on RateLimitedException {
        rethrow;
      } on ApiException catch (error) {
        // Local/configuration errors (e.g. missing OpenAPI credentials) fail
        // identically on every tier; surface them directly instead of
        // misreporting a copyright/VIP error.
        if (error.code == null) rethrow;
        lastError = error;
      }
    }
    if (lastError != null) throw lastError;
    throw const SongUnavailableException('歌曲不可播放（版权或会员限制）');
  }

  Future<Lyric> lyric(int id, {String? openId, String? songName}) async =>
      Lyric.fromPayload(
        await lyricPayload(id, openId: openId, songName: songName),
      );

  Future<LyricPayload> lyricPayload(
    int id, {
    String? openId,
    String? songName,
  }) async {
    final oid = await _resolveSongOpenId(
      id,
      openId: openId,
      songName: songName,
    );
    final body = await _call('/openapi/music/basic/song/lyric/get/v2', {
      'songId': oid,
    });
    final data = jsonMap(body['data']) ?? const <String, dynamic>{};
    return LyricPayload.fromOpenApi(data);
  }

  // -------------------------------------------------------------- like

  Future<void> like(int id, {String? openId, required bool like}) async {
    final oid = _resolveOpenId(id, openId, _songOpenIds, '歌曲');
    await _call('/openapi/music/basic/playlist/song/like/v2', {
      'songId': oid,
      'isLike': like,
    });
  }

  Future<List<int>> likedList() async {
    final star = await _call('/openapi/music/basic/playlist/star/get/v2', {});
    final data = jsonMap(star['data']);
    final oid = data == null ? null : openApiIdOf(data);
    if (oid == null || oid.isEmpty) return const [];
    final pl = Playlist.fromJson(data!);
    rememberPlaylist(pl);
    final songs = await _fetchAllPlaylistSongs(oid, pl.trackCount);
    return [for (final s in songs) if (s.id > 0) s.id];
  }
}
