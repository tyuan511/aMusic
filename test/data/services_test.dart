import 'package:amusic/data/ncm_api.dart';
import 'package:amusic/services/api_host.dart';
import 'package:amusic/services/library_service.dart';
import 'package:amusic/services/session_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_client.dart';

void main() {
  late ApiHost host;
  late FakeOpenApiClient client;
  late SessionService session;
  late LibraryService library;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    host = ApiHost(prefs: prefs);
    client = FakeOpenApiClient(handler: (_, _) async => {'code': 200});
    host.api = NcmApi(client);
    session = SessionService(host);
    library = LibraryService(host, session);
  });

  tearDown(() {
    library.dispose();
    session.dispose();
    host.dispose();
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
}
