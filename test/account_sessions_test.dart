import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';

class _Core implements CoreClient {
  final bus = StreamController<Map<String, dynamic>>.broadcast();
  final oldRequest = Completer<Map<String, dynamic>>();
  int generation = 0;
  bool expireFirst = false;
  @override
  Stream<Map<String, dynamic>> get updates => bus.stream;

  Map<String, dynamic> login(String id) => {
    'generation': ++generation,
    'user': {'id': id, 'name': id},
    'token': 'test-$id',
  };

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    expect(args['@generation'], generation);
    if (type == 'restoreSession') {
      final id = (args['token'] as String).substring('test-'.length);
      if (id == 'first' && expireFirst) {
        throw const ClientError('sessionExpired', 'Expired');
      }
      expect(args['accountId'], generation == 0 ? null : id);
      return login(id);
    }
    if (type == 'logout') return {'generation': ++generation};
    return oldRequest.future;
  }

  @override
  void dispose() => unawaited(bus.close());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('迁移旧登录，忽略旧响应，候选过期不退出当前账号', () async {
    FlutterSecureStorage.setMockInitialValues({
      'yunhugram.session.v1': 'test-first',
    });
    final core = _Core();
    final app = AppController()..client = core;
    addTearDown(app.dispose);
    await app.initialize();
    expect(app.activeAccountId, 'first');
    expect(
      await const FlutterSecureStorage().read(key: 'yunhugram.session.v1'),
      isNull,
    );
    final first = app.client!;
    final pending = expectLater(
      first.request('getProfile'),
      throwsA(
        isA<ClientError>().having((e) => e.kind, 'kind', 'accountChanged'),
      ),
    );
    await app.authenticated(core.login('second'));
    core.oldRequest.complete({'profile': 'first'});
    await pending;
    await app.switchAccount('first');
    expect(app.activeAccountId, 'first');
    await app.switchAccount('second');
    core.expireFirst = true;
    await expectLater(
      app.switchAccount('first'),
      throwsA(
        isA<ClientError>().having((e) => e.kind, 'kind', 'sessionExpired'),
      ),
    );
    expect(app.activeAccountId, 'second');
    expect((await app.credentials.readAccounts()).sessions.keys, ['second']);
    await app.logout();
    expect(app.phase, AppPhase.login);
  });
}
