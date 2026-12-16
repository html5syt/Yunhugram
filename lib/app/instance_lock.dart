import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 桌面端按账号粒度持有系统级排他文件锁，防止同一账号打开多个桌面窗口。
/// 进程正常退出或意外崩溃时操作系统会自动释放文件锁，不会留下死锁文件。
class AccountInstanceLock {
  AccountInstanceLock({Directory? directory}) : _overrideDir = directory;

  final Directory? _overrideDir;
  String? _heldAccountId;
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

  /// 尝试独占指定账号锁；若已被另一运行中实例持有，返回 false 且不释放当前已持有的锁。
  Future<bool> tryAcquire(String accountId) async {
    if (accountId.isEmpty) return true;
    if (_heldAccountId == accountId && _heldFile != null) return true;
    final dir = await _lockDir();
    if (dir == null) return true;
    final file = File(
      '${dir.path}${Platform.pathSeparator}account_${_safeName(accountId)}.lock',
    );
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
    _heldFile = raf;
    return true;
  }

  /// 检测指定账号是否正被其他桌面窗口持有。
  Future<bool> isLockedByOther(String accountId) async {
    if (accountId.isEmpty || _heldAccountId == accountId) return false;
    final dir = await _lockDir();
    if (dir == null) return false;
    final file = File(
      '${dir.path}${Platform.pathSeparator}account_${_safeName(accountId)}.lock',
    );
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
    _heldFile = null;
    _heldAccountId = null;
    if (raf == null) return;
    try {
      await raf.unlock();
    } catch (_) {}
    try {
      await raf.close();
    } catch (_) {}
  }
}
