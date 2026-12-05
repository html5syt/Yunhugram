import 'dart:async';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import '../core/account_vault.dart';
import '../core/client.dart';
import '../core/connection_status.dart';
import '../core/credentials.dart';
import '../ui/theme/theme.dart';

part 'account_sessions.dart';

enum AppPhase { starting, login, home, error }

enum AppTheme { system, day, night }

/// 保存应用设置，并把当前账号的会话交给对应页面。
class AppController extends ChangeNotifier {
  AppController({Credentials? credentials})
    : credentials = credentials ?? Credentials();

  AppPhase phase = AppPhase.starting;
  Locale locale = const Locale('zh');
  AppTheme theme = AppTheme.system;
  TgThemeStyle? themeStyle;
  TgAccent accent = TgAccent.classic;
  final Credentials credentials;
  CoreClient? _core;
  CoreClient? _scoped;
  AccountVault? _vault;
  Map<String, dynamic>? user;
  String? error;
  final warning = ValueNotifier<String?>(null);
  int generation = 0;
  ({int generation, ConnectionStatus status})? _lastConnection;
  StreamSubscription<Map<String, dynamic>>? _subscription;
  bool _disposed = false;
  bool _changing = false;
  bool _recovering = false;

  CoreClient? get client {
    final core = _core;
    if (core == null) return null;
    final current = generation;
    return _scoped ??= SessionClient(
      core,
      current,
      () => !_disposed && identical(_core, core) && generation == current,
    );
  }

  set client(CoreClient? value) {
    unawaited(_subscription?.cancel());
    _core = value;
    _scoped = null;
    _subscription = value?.updates.listen(_receiveUpdate);
  }

  bool get changingAccount => _changing;
  String? get activeAccountId => user?['id'] as String?;
  Iterable<AccountProfile> get accounts =>
      _vault?.sessions.values.map((s) => s.profile) ?? const [];

  /// 核心可能在主页挂载之前就报告连接状态。
  ConnectionStatus? get currentConnection =>
      _lastConnection?.generation == generation
      ? _lastConnection!.status
      : null;

  Future<void> initialize() async {
    if (_changing) return;
    await _changeAccount(() async {
      phase = AppPhase.starting;
      error = null;
      _notify();
      try {
        locale = Locale(await credentials.readLanguage() ?? 'zh');
        final savedTheme = await credentials.readTheme();
        theme = AppTheme.values.asNameMap()[savedTheme] ?? AppTheme.system;
        final savedStyle = await credentials.readThemeStyle();
        themeStyle = TgThemeStyle.values.asNameMap()[savedStyle];
        final savedAccent = await credentials.readAccent();
        accent = TgAccent.values.asNameMap()[savedAccent] ?? TgAccent.classic;
        if (_core == null) {
          final directory = await getApplicationSupportDirectory();
          final device = await credentials.deviceId();
          if (_disposed) return;
          client = YhClient({
            'device_id': device,
            'platform': Platform.operatingSystem,
            'cache_dir': directory.path,
          });
        }
        _vault ??= await credentials.readAccounts();
        await _restoreSaved();
      } on ClientError catch (e) {
        phase = AppPhase.error;
        error = e.message;
      } catch (_) {
        phase = AppPhase.error;
        error = '无法读取此设备的安全存储或应用目录，请检查权限后重试';
      }
    });
  }

  Future<void> authenticated(Map<String, dynamic> response) async {
    await _changeAccount(() => _acceptSession(response));
  }

  Future<void> switchAccount(String id) async {
    if (id == activeAccountId) return;
    await _changeAccount(() async {
      final session = _vault?.sessions[id];
      if (session == null) return;
      try {
        await _restore(session.token, id);
      } on ClientError catch (e) {
        // 候选账号失效时继续使用当前账号。
        if (e.kind == 'sessionExpired') {
          _vault = _vault?.remove(id);
          await _saveAccounts();
        }
        rethrow;
      }
    });
  }

  /// 备份只包含已保存的会话，不包含设备标识。
  AccountVault get accountBackup => _vault ?? const AccountVault();

  /// 不覆盖本机凭据或切换账号；启用其他账号时由服务端核验。
  Future<void> restoreAccountBackup(AccountVault incoming, int source) =>
      _changeAccount(() async {
        if (generation != source || phase != AppPhase.home) {
          throw SessionClient.changed;
        }
        final current = accountBackup;
        final merged = AccountVault(
          activeId: current.activeId,
          sessions: {...incoming.sessions, ...current.sessions},
        );
        try {
          await credentials.saveAccounts(merged);
        } catch (_) {
          throw const ClientError('storage', '无法保存登录信息，请检查系统安全存储权限');
        }
        if (_disposed || generation != source) throw SessionClient.changed;
        _vault = merged;
      });

  Future<void> logout() => _changeAccount(() => _leaveAccount('logout'));

  Future<void> clearLocal() =>
      _changeAccount(() => _leaveAccount('forgetSession'));

  /// 同步成功保存的头像或昵称，忽略上一账号迟到的响应。
  void applyProfileUser(Map<String, dynamic> value, int sourceGeneration) {
    if (_disposed || phase != AppPhase.home || generation != sourceGeneration) {
      return;
    }
    user = value;
    final profile = AccountProfile.fromJson(value);
    final session = _vault?.sessions[profile.id];
    if (session != null &&
        (session.profile.name != profile.name ||
            session.profile.avatarUrl != profile.avatarUrl)) {
      _vault = _vault!.activate(profile, session.token);
      unawaited(_saveAccounts());
    }
    notifyListeners();
  }

  Future<void> setLanguage(String value) async {
    if (locale.languageCode == value) return;
    try {
      await credentials.saveLanguage(value);
    } catch (_) {
      throw const ClientError('storage', '无法保存语言选择，请检查系统安全存储权限');
    }
    if (_disposed) return;
    locale = Locale(value);
    notifyListeners();
  }

  /// 先保存选择，成功后再通知各页换色。
  Future<void> setTheme(AppTheme value) async {
    if (theme == value) return;
    try {
      await credentials.saveTheme(value.name);
    } catch (_) {
      throw const ClientError('storage', '无法保存主题，请检查系统安全存储权限');
    }
    if (_disposed) return;
    theme = value;
    notifyListeners();
  }

  Future<void> setThemeStyle(TgThemeStyle value) async {
    final targetMode = switch (value) {
      TgThemeStyle.classic || TgThemeStyle.day => AppTheme.day,
      TgThemeStyle.tinted || TgThemeStyle.night => AppTheme.night,
    };
    if (themeStyle == value && theme == targetMode) return;
    try {
      await credentials.saveThemeStyle(value.name);
      await credentials.saveTheme(targetMode.name);
    } catch (_) {
      throw ClientError('storage', '无法保存外观设置');
    }
    themeStyle = value;
    theme = targetMode;
    _notify();
  }

  Future<void> setAccent(TgAccent value) async {
    if (accent == value) return;
    try {
      await credentials.saveAccent(value.name);
    } catch (_) {
      throw const ClientError('storage', '无法保存主题色，请检查系统安全存储权限');
    }
    if (_disposed) return;
    accent = value;
    notifyListeners();
  }

  void toggleLanguage() {
    locale = Locale(locale.languageCode == 'zh' ? 'en' : 'zh');
    notifyListeners();
    unawaited(
      credentials.saveLanguage(locale.languageCode).catchError((Object _) {
        if (!_disposed) warning.value = '无法保存语言选择，请检查系统安全存储权限';
      }),
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    _core?.dispose();
    warning.dispose();
    super.dispose();
  }
}
