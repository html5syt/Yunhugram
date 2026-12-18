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

  Future<void> _restore(
    String token,
    String? id, {
    AccountProfile? cachedProfile,
  }) async {
    final fast =
        detachedWindow && cachedProfile != null && cachedProfile.id.isNotEmpty;
    final response = await client!.request('restoreSession', {
      'token': token,
      'accountId': ?id,
      if (fast) 'fast': true,
      if (fast)
        'cachedUser': {
          'id': cachedProfile.id,
          'name': cachedProfile.name,
          'avatarUrl': cachedProfile.avatarUrl,
        },
    });
    await _acceptSession(response, skipPersist: fast);
  }

  Future<void> _refreshLockedAccounts() async {
    final ids = _vault?.sessions.keys.toList() ?? const <String>[];
    final locked = <String>{};
    for (final id in ids) {
      if (await instanceLock.isLockedByOther(id)) {
        locked.add(id);
      }
    }
    lockedAccountIds = locked;
  }

  Future<void> _restoreSaved() async {
    while (!_disposed && _vault?.activeToken != null) {
      final candidateId = _vault!.activeId;
      if (_shouldLockInstance &&
          candidateId != null &&
          candidateId.isNotEmpty &&
          !await instanceLock.tryAcquire(candidateId)) {
        conflictAccountId = candidateId;
        await _refreshLockedAccounts();
        if (!_disposed) phase = AppPhase.accountConflict;
        return;
      }
      try {
        final initialAccountId = _initialAccountId;
        final initialUserName = _initialUserName;
        final preferredId =
            detachedWindow &&
                initialAccountId != null &&
                initialAccountId.isNotEmpty &&
                _vault!.sessions.containsKey(initialAccountId)
            ? initialAccountId
            : candidateId;
        final session = preferredId == null
            ? null
            : _vault!.sessions[preferredId];
        final activeProfile =
            session?.profile ??
            (detachedWindow &&
                    preferredId != null &&
                    preferredId.isNotEmpty &&
                    initialUserName != null
                ? AccountProfile(
                    preferredId,
                    initialUserName,
                    _initialUserAvatar ?? '',
                  )
                : null);
        await _restore(
          session?.token ?? _vault!.activeToken!,
          preferredId,
          cachedProfile: activeProfile,
        );
        return;
      } on ClientError catch (e) {
        if (e.kind != 'sessionExpired') rethrow;
        if (_shouldLockInstance &&
            candidateId != null &&
            instanceLock.heldAccountId == candidateId) {
          await instanceLock.release();
        }
        _vault = _vault!.remove(candidateId);
        await _saveAccounts();
      }
    }
    if (!_disposed) phase = AppPhase.login;
  }

  Future<void> _acceptSession(
    Map<String, dynamic> response, {
    bool skipPersist = false,
  }) async {
    if (_disposed) return;
    final next = response['generation'] as int;
    if (next <= generation) throw SessionClient.changed;
    final value = response['user'] as Map<String, dynamic>;
    final nextId = (value['id'] as String?) ?? '';
    if (_shouldLockInstance &&
        nextId.isNotEmpty &&
        !await instanceLock.tryAcquire(nextId)) {
      throw const ClientError('accountInUse', '该账号已在另一个窗口中打开');
    }
    conflictAccountId = null;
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
    if (!skipPersist && !detachedWindow) {
      await _saveAccounts();
      unawaited(_syncWallpaperFromCloud(next));
    }
  }

  Future<void> _syncWallpaperFromCloud(int sourceGen) async {
    if (_disposed || client == null) return;
    try {
      final data = await client!.request('getChatBackgrounds');
      if (_disposed || generation != sourceGen) return;
      final url = (data['globalUrl'] as String?) ?? '';
      if (url.isNotEmpty && url != preferences.chatWallpaperUrl) {
        await updatePreferences(chatWallpaperUrl: url);
      }
    } catch (_) {
      // 拉取云端壁纸失败时保持本地已有壁纸。
    }
  }

  Future<void> _leaveAccount(String command) async {
    final response = await client!.request(command);
    if (_disposed) return;
    _detachSession(response['generation'] as int);
    _notify();
    await _recoverSession();
  }

  void _detachSession(int next) {
    if (_shouldLockInstance) {
      unawaited(instanceLock.release());
    }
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
