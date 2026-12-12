import 'dart:math';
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
  static const _storage = FlutterSecureStorage();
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
  Future<AccountVault> readAccounts() async {
    await _writes.settled;
    final saved = await _storage.read(key: _accounts);
    if (saved != null) return AccountVault.decode(saved);
    return AccountVault(legacy: await _storage.read(key: _legacySession));
  }

  Future<void> saveAccounts(AccountVault value) => _writes.run(() async {
    await _storage.write(key: _accounts, value: value.encode());
    await _storage.delete(key: _legacySession);
  });

  Future<String?> readLanguage() => _storage.read(key: _language);
  Future<void> saveLanguage(String value) =>
      _writes.run(() => _storage.write(key: _language, value: value));
  Future<String?> readTheme() async {
    await _writes.settled;
    return _storage.read(key: _theme);
  }

  Future<void> saveTheme(String value) =>
      _writes.run(() => _storage.write(key: _theme, value: value));

  Future<String?> readThemeStyle() => _storage.read(key: _themeStyle);
  Future<void> saveThemeStyle(String value) =>
      _writes.run(() => _storage.write(key: _themeStyle, value: value));
  Future<String?> readAccent() => _storage.read(key: _accent);

  Future<void> saveAccent(String value) =>
      _writes.run(() => _storage.write(key: _accent, value: value));

  Future<String?> readEmoji() => _storage.read(key: _emoji);
  Future<void> saveEmoji(String value) =>
      _writes.run(() => _storage.write(key: _emoji, value: value));

  Future<String?> readPreferences() => _storage.read(key: _prefs);
  Future<void> savePreferences(String value) =>
      _writes.run(() => _storage.write(key: _prefs, value: value));

  Future<bool> readVoiceTrimConfirmed() async =>
      await _storage.read(key: _voiceTrimConfirmed) == 'true';

  Future<void> saveVoiceTrimConfirmed() => _writes.run(
    () => _storage.write(key: _voiceTrimConfirmed, value: 'true'),
  );

  Future<String> deviceId() async {
    final saved = await _storage.read(key: _device);
    if (saved != null) return saved;
    final random = Random.secure();
    final value = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _writes.run(() => _storage.write(key: _device, value: value));
    return value;
  }
}
