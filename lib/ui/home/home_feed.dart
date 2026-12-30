import '../../models/discovery.dart';
import '../../models/playlist.dart';
import '../../models/user.dart';
import '../../services/app.dart';
import '../browse_widgets/future_section.dart';

/// Chips of the home page (car OpenAPI subset).
enum HomeChip {
  all('全部'),
  charts('排行'),
  playlists('歌单');

  const HomeChip(this.label);

  final String label;
}

/// Time-of-day greeting shown above the home chips.
String greetingFor(int hour) {
  if (hour < 5) return '夜深了';
  if (hour < 11) return '早上好';
  if (hour < 13) return '中午好';
  if (hour < 18) return '下午好';
  return '晚上好';
}

/// "晚上好，昵称" (or just the greeting for guests).
String greetingLine(int hour, String? nickname) {
  final greeting = greetingFor(hour);
  if (nickname == null || nickname.trim().isEmpty) return greeting;
  return '$greeting，${nickname.trim()}';
}

/// Independent home sections; each loads (and fails) on its own.
class HomeFeed {
  HomeFeed({required this.loggedIn})
    : discover = guardFuture(app.library.discoverPlaylists()),
      toplists = guardFuture(app.library.toplists()),
      collections = guardFuture(
        loggedIn
            ? app.library.userCollections()
            : Future.value(UserCollections.empty),
      );

  final bool loggedIn;
  final Future<List<Playlist>> discover;
  final Future<List<Toplist>> toplists;
  final Future<UserCollections> collections;

  /// Official charts first (they carry the top-3 preview).
  Future<List<Toplist>> get officialCharts => toplists.then(
    (lists) => [
      ...lists.where((list) => list.isOfficial),
      ...lists.where((list) => !list.isOfficial),
    ],
  );
}
