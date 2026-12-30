import 'package:amusic/data/openapi_client.dart';

typedef RecordedRequest = ({String path, Map<String, dynamic> bizParams});

typedef FakeHandler =
    Future<Map<String, dynamic>> Function(
      String path,
      Map<String, dynamic> bizParams,
    );

/// In-memory [OpenApiClient] that records calls and answers via [handler].
class FakeOpenApiClient extends OpenApiClient {
  FakeOpenApiClient({required this.handler, super.initialTokens})
    : super(
        device: DeviceProfile(deviceId: 'TESTDEVICEID0123456789ABCDEF0123'),
      );

  FakeHandler handler;
  final List<RecordedRequest> calls = [];

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> bizParams, {
    bool requireToken = true,
  }) async {
    calls.add((path: path, bizParams: Map<String, dynamic>.from(bizParams)));
    return handler(path, bizParams);
  }
}
