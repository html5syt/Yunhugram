import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 桌面端按账号粒度持有系统级排他文件锁，防止同一账号打开多个桌面窗口。
/// 进程正常退出或意外崩溃时操作系统会自动释放文件锁，不会留下死锁文件。
class AccountInstanceLock {
  AccountInstanceLock({Directory? directory}) : _overrideDir = directory;

  // POSIX 的 fcntl 锁按进程而非文件描述符生效；同进程内辅以路径集合，避免二次打开误判或误释放。
  static final Set<String> _inProcessHeld = <String>{};

  final Directory? _overrideDir;
  String? _heldAccountId;
  String? _heldLockPath;
  RandomAccessFile? _heldFile;

  String? get heldAccountId => _heldAccountId;

  Future<Directory?> _lockDir() async {
    try {
      final base = _overrideDir ?? await getApplicationSupportDirectory();
      final dir = Directory('${base.path}${Platform.pathSeparator}locks');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _safeName(String accountId) =>
      accountId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  /// 尝试独占指定账号锁；若已被另一运行中窗口持有，返回 false 且不释放当前已持有的锁。
  Future<bool> tryAcquire(String accountId) async {
    if (accountId.isEmpty) return true;
    if (_heldAccountId == accountId && _heldFile != null) return true;
    final dir = await _lockDir();
    if (dir == null) return true;
    final lockPath =
        '${dir.path}${Platform.pathSeparator}account_${_safeName(accountId)}.lock';
    if (_inProcessHeld.contains(lockPath)) {
      return false;
    }
    final file = File(lockPath);
    RandomAccessFile? raf;
    try {
      raf = await file.open(mode: FileMode.write);
      await raf.lock(FileLock.exclusive);
      await raf.truncate(0);
      await raf.writeString('$pid');
      await raf.flush();
    } on FileSystemException {
      try {
        await raf?.close();
      } catch (_) {}
      return false;
    } catch (_) {
      try {
        await raf?.close();
      } catch (_) {}
      return true;
    }

    // 新账号锁获取成功后再释放旧锁，切换失败时不会丢失当前会话锁。
    await release();
    _heldAccountId = accountId;
    _heldLockPath = lockPath;
    _heldFile = raf;
    _inProcessHeld.add(lockPath);
    return true;
  }

  /// 检测指定账号是否正被其他桌面窗口持有。
  Future<bool> isLockedByOther(String accountId) async {
    if (accountId.isEmpty || _heldAccountId == accountId) return false;
    final dir = await _lockDir();
    if (dir == null) return false;
    final lockPath =
        '${dir.path}${Platform.pathSeparator}account_${_safeName(accountId)}.lock';
    if (_inProcessHeld.contains(lockPath)) return true;
    final file = File(lockPath);
    if (!await file.exists()) return false;
    RandomAccessFile? raf;
    try {
      raf = await file.open(mode: FileMode.write);
      await raf.lock(FileLock.exclusive);
      await raf.unlock();
      await raf.close();
      return false;
    } on FileSystemException {
      try {
        await raf?.close();
      } catch (_) {}
      return true;
    } catch (_) {
      try {
        await raf?.close();
      } catch (_) {}
      return false;
    }
  }

  Future<void> release() async {
    final raf = _heldFile;
    final lockPath = _heldLockPath;
    _heldFile = null;
    _heldLockPath = null;
    _heldAccountId = null;
    if (lockPath != null) {
      _inProcessHeld.remove(lockPath);
    }
    if (raf == null) return;
    try {
      await raf.unlock();
    } catch (_) {}
    try {
      await raf.close();
    } catch (_) {}
  }
}
