import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/async_cache.dart';
import '../core/errors.dart';
import '../data/ncm_api.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/discovery.dart';
import '../models/lyric_payload.dart';
import '../models/paged.dart';
import '../models/playlist.dart';
import '../models/search.dart';
import '../models/song.dart';
import '../models/user.dart';
import 'api_host.dart';
import 'session_service.dart';

/// Cached read API for the UI plus the user's liked song ids and car-supported
/// mutations (like/unlike song, subscribe/unsubscribe playlist).
class LibraryService {
  LibraryService(this._host, this._session) {
    _scopeUid = _session.value.profile?.id;
    _hydrateLikedIds(_scopeUid);
    _session.addListener(_onSessionChanged);
  }

  void _hydrateLikedIds(int? uid) {
    if (uid == null) return;
    final raw = _host.cachedLikedIdsJson;
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['uid'] == uid && decoded['ids'] is List) {
        likedIds.value = {
          for (final id in decoded['ids'] as List)
            if (id is num) id.toInt(),
        };
      }
    } on Object {
      // Ignore corrupt cache.
    }
  }

  void _persistLikedIds(int? uid, Set<int> ids) {
    if (uid == null) {
      unawaited(_host.setCachedLikedIdsJson(null));
      return;
    }
    unawaited(
      _host.setCachedLikedIdsJson(
        jsonEncode({'uid': uid, 'ids': ids.toList(growable: false)}),
      ),
    );
  }

  final ApiHost _host;
  final SessionService _session;

  NcmApi get _api => _host.api;

  final ValueNotifier<Set<int>> likedIds = ValueNotifier(const {});

  int? _scopeUid;
  int? _likedPlaylistId;

  final AsyncCache<String, Playlist> _playlists = AsyncCache(
    ttl: const Duration(minutes: 10),
    maxEntries: 24,
  );
  final AsyncCache<int, UserCollections> _collections = AsyncCache(
    ttl: const Duration(minutes: 5),
    maxEntries: 2,
  );
  final AsyncCache<String, UserDetail> _userDetails = AsyncCache(
    ttl: const Duration(minutes: 10),
    maxEntries: 4,
  );
  final AsyncCache<String, List<PlayRecordEntry>> _playRecords = AsyncCache(
    ttl: const Duration(minutes: 5),
    maxEntries: 2,
  );
  final AsyncCache<String, Playlist> _dailyRecommend = AsyncCache(
    ttl: const Duration(minutes: 30),
    maxEntries: 1,
  );
  final AsyncCache<String, List<Playlist>> _discover = AsyncCache(
    ttl: const Duration(minutes: 10),
    maxEntries: 2,
  );
  final AsyncCache<String, ({List<Song> songs, int total})> _search =
      AsyncCache(ttl: const Duration(minutes: 5), maxEntries: 24);
  final AsyncCache<String, Object> _searchPages = AsyncCache(
    ttl: const Duration(minutes: 5),
    maxEntries: 36,
  );
  final AsyncCache<String, List<String>> _hotWords = AsyncCache(
    ttl: const Duration(hours: 1),
    maxEntries: 1,
  );
  final AsyncCache<String, List<Toplist>> _toplists = AsyncCache(
    ttl: const Duration(minutes: 30),
    maxEntries: 1,
  );
  final AsyncCache<String, PlaylistCatalogue> _categories = AsyncCache(
    ttl: const Duration(days: 1),
    maxEntries: 1,
  );
  final AsyncCache<String, Object> _feeds = AsyncCache(
    ttl: const Duration(minutes: 30),
    maxEntries: 48,
  );
  final AsyncCache<String, Object> _artists = AsyncCache(
    ttl: const Duration(minutes: 45),
    maxEntries: 48,
  );
  final AsyncCache<String, Album> _albums = AsyncCache(
    ttl: const Duration(hours: 1),
    maxEntries: 24,
  );
  final AsyncCache<String, LyricPayload> _lyrics = AsyncCache(
    ttl: const Duration(hours: 6),
    maxEntries: 32,
  );

  String get scope => _session.value.profile?.id.toString() ?? 'guest';

  int? get _uid => _session.value.profile?.id;

  void _onSessionChanged() {
    final uid = _session.value.profile?.id;
    if (uid == _scopeUid) return;
    _scopeUid = uid;
    _likedPlaylistId = null;
    likedIds.value = const {};
    clearCaches();
    unawaited(refreshLikedIds());
  }

  bool isLiked(int songId) => likedIds.value.contains(songId);

  Future<void> refreshLikedIds() async {
    final uid = _uid;
    if (uid == null) {
      likedIds.value = const {};
      _persistLikedIds(null, const {});
      return;
    }
    try {
      final ids = (await _api.likedList()).toSet();
      if (_uid == uid) {
        likedIds.value = ids;
        _persistLikedIds(uid, ids);
      }
    } on AppException {
      // Non-fatal.
    }
  }

  Future<bool> toggleLike(int songId, {String? openId, required bool like}) async {
    final previous = likedIds.value;
    final next = {...previous};
    if (like) {
      next.add(songId);
    } else {
      next.remove(songId);
    }
    likedIds.value = next;
    try {
      await _api.like(songId, openId: openId, like: like);
      _persistLikedIds(_uid, next);
      final likedPlaylist = _likedPlaylistId;
      if (likedPlaylist != null) invalidatePlaylist(likedPlaylist);
      return true;
    } catch (error, stack) {
      debugPrint('[like] $songId like=$like failed: $error\n$stack');
      likedIds.value = previous;
      return false;
    }
  }

  // ------------------------------------------------------------ account

  Future<UserCollections> userCollections() async {
    final uid = _uid;
    if (uid == null) return UserCollections.empty;
    final result = await _collections.get(uid, _api.userCollections);
    _likedPlaylistId = result.liked?.id ?? _likedPlaylistId;
    return result;
  }

  Future<UserDetail?> userDetail() async {
    final uid = _uid;
    if (uid == null) return null;
    return _userDetails.get('$scope|$uid', _api.userDetail);
  }

  Future<List<PlayRecordEntry>> playRecord() async {
    final uid = _uid;
    if (uid == null) return const [];
    return _playRecords.get('$scope|$uid', _api.playRecord);
  }

  Future<void> scrobble(
    int songId, {
    String? songOpenId,
    int? sourceId,
    int seconds = 0,
  }) async {
    if (_uid == null) return;
    try {
      await _api.scrobble(
        songId,
        songOpenId: songOpenId,
        sourceId: sourceId,
        seconds: seconds,
      );
      _playRecords.clear();
    } on AppException {
      // Best effort.
    }
  }

  Future<void> subscribePlaylist(
    int id, {
    String? openId,
    required bool subscribe,
  }) async {
    await _api.subscribePlaylist(id, openId: openId, subscribe: subscribe);
    invalidatePlaylist(id);
    _collections.clear();
  }

  // ------------------------------------------------------------ playlists

  Future<Playlist> playlistDetail(int id, {String? openId}) {
    if (id == Playlist.dailyRecommendId) {
      return _dailyRecommend.get('$scope|daily', () async {
        final songs = await _api.dailyRecommendSongs();
        return Playlist(
          id: Playlist.dailyRecommendId,
          name: '每日歌曲推荐',
          description: '根据你的口味生成，每天 6:00 更新',
          tracks: songs,
          isDailyRecommend: true,
        );
      });
    }
    return _playlists.get(
      '$scope|$id',
      () => _api.playlistDetail(id, openId: openId),
    );
  }

  Future<List<Playlist>> discoverPlaylists() => _discover.get(
    scope,
    () => _api.topPlaylists(cat: '推荐', limit: 24).then((p) => p.items),
  );

  void invalidatePlaylist(int id) {
    if (id == Playlist.dailyRecommendId) {
      _dailyRecommend.clear();
      return;
    }
    _playlists.invalidateWhere((key) => key.endsWith('|$id'));
  }

  // ------------------------------------------------------------ discovery

  Future<List<Song>> personalFm() => _api.personalFm();

  Future<List<Toplist>> toplists() => _toplists.get(scope, _api.toplists);

  Future<PlaylistCatalogue> playlistCategories() =>
      _categories.get(scope, _api.playlistCategories);

  Future<PagedList<Playlist>> topPlaylists({
    String cat = '推荐',
    int limit = 30,
    int offset = 0,
  }) => _typed(
    _feeds,
    '$scope|top|$cat|$limit|$offset',
    () => _api.topPlaylists(cat: cat, limit: limit, offset: offset),
  );

  // --------------------------------------------------------------- search

  Future<List<String>> hotSearchWords() =>
      _hotWords.get('hot', _api.hotSearchWords);

  Future<List<String>> searchSuggest(String keyword) =>
      _api.searchSuggest(keyword);

  Future<SearchSuggestions> searchSuggestions(String keyword) =>
      _api.searchSuggestions(keyword);

  Future<({List<Song> songs, int total})> searchSongs(
    String keyword, {
    int offset = 0,
    int limit = 30,
  }) => _search.get(
    '$scope|$keyword|$offset|$limit',
    () => _api.searchSongs(keyword, offset: offset, limit: limit),
  );

  Future<SearchPage<Album>> searchAlbums(
    String keyword, {
    int offset = 0,
    int limit = 30,
  }) => _typed(
    _searchPages,
    '$scope|album|$keyword|$offset|$limit',
    () => _api.searchAlbums(keyword, offset: offset, limit: limit),
  );

  Future<SearchPage<Artist>> searchArtists(
    String keyword, {
    int offset = 0,
    int limit = 30,
  }) => _typed(
    _searchPages,
    '$scope|artist|$keyword|$offset|$limit',
    () => _api.searchArtists(keyword, offset: offset, limit: limit),
  );

  Future<SearchPage<Playlist>> searchPlaylists(
    String keyword, {
    int offset = 0,
    int limit = 30,
  }) => _typed(
    _searchPages,
    '$scope|playlist|$keyword|$offset|$limit',
    () => _api.searchPlaylists(keyword, offset: offset, limit: limit),
  );

  // --------------------------------------------------------------- artist

  Future<ArtistDetail> artistDetail(int id, {String? openId}) => _typed(
    _artists,
    '$scope|detail|$id',
    () => _api.artistDetail(id, openId: openId),
  );

  Future<List<Song>> artistTopSongs(int id, {String? openId}) => _typed(
    _artists,
    '$scope|top|$id',
    () => _api.artistTopSongs(id, openId: openId),
  );

  Future<PagedList<Song>> artistSongs(
    int id, {
    String? openId,
    String order = 'hot',
    int limit = 50,
    int offset = 0,
  }) => _typed(
    _artists,
    '$scope|songs|$id|$order|$limit|$offset',
    () => _api.artistSongs(
      id,
      openId: openId,
      order: order,
      limit: limit,
      offset: offset,
    ),
  );

  Future<PagedList<Album>> artistAlbums(
    int id, {
    String? openId,
    int limit = 30,
    int offset = 0,
  }) => _typed(
    _artists,
    '$scope|albums|$id|$limit|$offset',
    () => _api.artistAlbums(
      id,
      openId: openId,
      limit: limit,
      offset: offset,
    ),
  );

  // ---------------------------------------------------------------- album

  Future<Album> albumDetail(int id, {String? openId}) => _albums.get(
    '$scope|$id',
    () => _api.albumDetail(id, openId: openId),
  );

  // --------------------------------------------------------------- lyrics

  Future<LyricPayload> lyricPayload(int songId, {String? openId}) => _lyrics.get(
    '$scope|$songId',
    () => _api.lyricPayload(songId, openId: openId),
  );

  // ---------------------------------------------------------------- misc

  static Future<T> _typed<T extends Object>(
    AsyncCache<String, Object> cache,
    String key,
    Future<T> Function() loader,
  ) async => await cache.get(key, loader) as T;

  void clearCaches() {
    _playlists.clear();
    _collections.clear();
    _userDetails.clear();
    _playRecords.clear();
    _dailyRecommend.clear();
    _discover.clear();
    _search.clear();
    _searchPages.clear();
    _hotWords.clear();
    _toplists.clear();
    _categories.clear();
    _feeds.clear();
    _artists.clear();
    _albums.clear();
    _lyrics.clear();
  }

  void dispose() => _session.removeListener(_onSessionChanged);
}
