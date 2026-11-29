part of 'controller.dart';

extension _AccountSessions on AppController {
  void _receiveUpdate(Map<String, dynamic> event) {
    if (_disposed) return;
    final source = event['generation'] as int?;
    switch (event['@type']) {
      case 'updateConnection' when source != null:
        // 新连接可能先于换号结果到达，旧连接不能再覆盖它。
        if (source >= generation &&
            source >= (_lastConnection?.generation ?? 0)) {
          _lastConnection = (
            generation: source,
            status: readConnectionStatus(event),
          );
        }
      case 'updateWarning' when source == null || source == generation:
        warning.value = event['message'] as String;
      case 'updateAuthorization'
          when source != null &&
              event['state'] == 'loginRequired' &&
              event['previousGeneration'] == generation:
        _detachSession(source);
        _recovering = true;
        _notify();
        if (!_changing) unawaited(_changeAccount(() async {}));
    }
  }

  Future<void> _changeAccount(Future<void> Function() action) async {
    if (_disposed) throw const ClientError('closed', '客户端已关闭');
    if (_changing) throw const ClientError('busy', '正在处理登录信息，请稍后重试');
    _changing = true;
    _notify();
    try {
      await action();
    } finally {
      if (_recovering && !_disposed) {
        _recovering = false;
        await _recoverSession();
      }
      _changing = false;
      _notify();
    }
  }

  Future<void> _restore(String token, String? id) async {
    final response = await client!.request('restoreSession', {
      'token': token,
      'accountId': ?id,
    });
    await _acceptSession(response);
  }

  Future<void> _restoreSaved() async {
    while (!_disposed && _vault?.activeToken != null) {
      try {
        await _restore(_vault!.activeToken!, _vault!.activeId);
        return;
      } on ClientError catch (e) {
        if (e.kind != 'sessionExpired') rethrow;
        _vault = _vault!.remove(_vault!.activeId);
        await _saveAccounts();
      }
    }
    if (!_disposed) phase = AppPhase.login;
  }

  Future<void> _acceptSession(Map<String, dynamic> response) async {
    if (_disposed) return;
    final next = response['generation'] as int;
    if (next <= generation) throw SessionClient.changed;
    final value = response['user'] as Map<String, dynamic>;
    _vault = (_vault ?? const AccountVault()).activate(
      AccountProfile.fromJson(value),
      response['token'] as String,
    );
    _recovering = false;
    generation = next;
    _scoped = null;
    user = value;
    phase = AppPhase.home;
    _notify();
    await _saveAccounts();
  }

  Future<void> _leaveAccount(String command) async {
    final response = await client!.request(command);
    if (_disposed) return;
    _detachSession(response['generation'] as int);
    _notify();
    await _recoverSession();
  }

  void _detachSession(int next) {
    _vault = (_vault ?? const AccountVault()).remove(
      activeAccountId ?? _vault?.activeId,
    );
    generation = next;
    _scoped = null;
    user = null;
    phase = AppPhase.starting;
  }

  Future<void> _recoverSession() async {
    await _saveAccounts();
    if (_disposed) return;
    try {
      await _restoreSaved();
    } on ClientError catch (e) {
      phase = AppPhase.error;
      error = e.message;
    }
  }

  Future<void> _saveAccounts() async {
    try {
      await credentials.saveAccounts(_vault!);
    } catch (_) {
      if (!_disposed) warning.value = '无法更新本机登录信息，请检查系统安全存储权限';
    }
  }
}
