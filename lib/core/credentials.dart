import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'account_vault.dart';

/// 会话保存与清除按顺序执行；失败结果返回调用方，但后续操作仍可重试。
class SerialWrites {
  Future<void> _tail = Future.value();
  Future<void> get settled => _tail;
  Future<void> run(Future<void> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.catchError((Object _) {});
    return result;
  }
}

/// 仅使用系统安全存储，键名包含应用命名空间，避免与其他应用冲突。
class Credentials {
  /// Android 端在密钥库损坏或系统升级密钥失效时自动重置异常条目，避免启动阶段彻底卡死。
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: true),
  );
  static const _legacySession = 'yunhugram.session.v1',
      _accounts = 'yunhugram.accounts.v1',
      _device = 'yunhugram.device.v1',
      _language = 'yunhugram.language.v1',
      _theme = 'yunhugram.theme.v1',
      _themeStyle = 'yunhugram.theme_style.v1',
      _accent = 'yunhugram.accent.v1',
      _emoji = 'yunhugram.emoji.v1',
      _prefs = 'yunhugram.prefs.v1',
      _voiceTrimConfirmed = 'yunhugram.voice_trim_confirmed.v1';
  final _writes = SerialWrites();

  /// 安全读取单个条目：Android 端遇到旧密钥库损坏异常时清理并重试一次。
  Future<String?> _readKey(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (error) {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          await _storage.delete(key: key);
          return null;
        } catch (_) {
          // 继续抛出原始错误交由上层处理。
        }
      }
      rethrow;
    }
  }

  /// 安全写入单个条目：Android 端在旧密文异常时先清理再写入。
  Future<void> _writeKey(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (error) {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          await _storage.delete(key: key);
          await _storage.write(key: key, value: value);
          return;
        } catch (_) {
          // 继续抛出原始错误交由上层处理。
        }
      }
      rethrow;
    }
  }

  Future<AccountVault> readAccounts() async {
    await _writes.settled;
    final saved = await _readKey(_accounts);
    if (saved != null) return AccountVault.decode(saved);
    return AccountVault(legacy: await _readKey(_legacySession));
  }

  Future<void> saveAccounts(AccountVault value) => _writes.run(() async {
    await _writeKey(_accounts, value.encode());
    await _storage.delete(key: _legacySession);
  });

  Future<String?> readLanguage() => _readKey(_language);
  Future<void> saveLanguage(String value) =>
      _writes.run(() => _writeKey(_language, value));
  Future<String?> readTheme() async {
    await _writes.settled;
    return _readKey(_theme);
  }

  Future<void> saveTheme(String value) =>
      _writes.run(() => _writeKey(_theme, value));

  Future<String?> readThemeStyle() => _readKey(_themeStyle);
  Future<void> saveThemeStyle(String value) =>
      _writes.run(() => _writeKey(_themeStyle, value));
  Future<String?> readAccent() => _readKey(_accent);

  Future<void> saveAccent(String value) =>
      _writes.run(() => _writeKey(_accent, value));

  Future<String?> readEmoji() => _readKey(_emoji);
  Future<void> saveEmoji(String value) =>
      _writes.run(() => _writeKey(_emoji, value));

  Future<String?> readPreferences() => _readKey(_prefs);
  Future<void> savePreferences(String value) =>
      _writes.run(() => _writeKey(_prefs, value));

  Future<bool> readVoiceTrimConfirmed() async =>
      await _readKey(_voiceTrimConfirmed) == 'true';

  Future<void> saveVoiceTrimConfirmed() => _writes.run(
    () => _writeKey(_voiceTrimConfirmed, 'true'),
  );

  Future<String> deviceId() async {
    final saved = await _readKey(_device);
    if (saved != null) return saved;
    final random = Random.secure();
    final value = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _writes.run(() => _writeKey(_device, value));
    return value;
  }
}
