import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import '../core/account_vault.dart';
import 'instance_lock.dart';
import '../core/client.dart';
import '../core/connection_status.dart';
import '../core/credentials.dart';
import '../core/notifications.dart';
import '../ui/theme/preferences.dart';
import '../ui/theme/theme.dart';

part 'account_sessions.dart';

enum AppPhase { starting, login, accountConflict, home, error }

enum AppTheme { system, day, night }

/// 保存应用设置，并把当前账号的会话交给对应页面。
class AppController extends ChangeNotifier {
  AppController({
    Credentials? credentials,
    AccountInstanceLock? instanceLock,
    this.enforceInstanceLock = true,
    this.detachedWindow = false,
    String? initialLocale,
    String? initialTheme,
    String? initialThemeStyle,
    String? initialAccent,
    String? initialPrefsJson,
    String? initialDeviceId,
    String? initialCacheDir,
    this._initialAccountId,
    this._initialUserName,
    this._initialUserAvatar,
  }) : credentials = credentials ?? Credentials(),
       instanceLock = instanceLock ?? AccountInstanceLock(),
       _hasInitialSnapshot =
           initialLocale != null ||
           initialTheme != null ||
           initialPrefsJson != null,
       _deviceId = initialDeviceId,
       _cacheDir = initialCacheDir {
    if (initialLocale != null && initialLocale.isNotEmpty) {
      locale = Locale(initialLocale);
    }
    if (initialTheme != null) {
      theme = AppTheme.values.asNameMap()[initialTheme] ?? theme;
    }
    if (initialThemeStyle != null) {
      themeStyle = TgThemeStyle.values.asNameMap()[initialThemeStyle];
    }
    if (initialAccent != null) {
      accent = TgAccent.values.asNameMap()[initialAccent] ?? accent;
    }
    if (initialPrefsJson != null && initialPrefsJson.isNotEmpty) {
      preferences = _decodePreferences(initialPrefsJson);
    }
  }

  /// 最近一次主窗口活跃时的非敏感启动快照，供独立对话窗口快速初始化并跳过重复安全存储读取。
  static ({
    String locale,
    String theme,
    String? themeStyle,
    String accent,
    String prefsJson,
    String? deviceId,
    String? cacheDir,
    String? accountId,
    String? userName,
    String? userAvatar,
  })? latestDetachedSnapshot;

  final AccountInstanceLock instanceLock;
  final bool enforceInstanceLock;
  final bool detachedWindow;
  final bool _hasInitialSnapshot;
  String? _deviceId;
  String? _cacheDir;
  final String? _initialAccountId;
  final String? _initialUserName;
  final String? _initialUserAvatar;
  String? conflictAccountId;
  Set<String> lockedAccountIds = const {};

  bool get _shouldLockInstance =>
      enforceInstanceLock &&
      (Platform.isWindows || Platform.isMacOS || Platform.isLinux) &&
      !WidgetsBinding.instance.runtimeType.toString().contains('Test');

  AppPhase phase = AppPhase.starting;
  Locale locale = const Locale('zh');
  AppTheme theme = AppTheme.system;
  TgThemeStyle? themeStyle;
  TgAccent accent = TgAccent.classic;
  TgPreferencesData preferences = const TgPreferencesData();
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
        final skipSettingsReads = detachedWindow && _hasInitialSnapshot;
        final needCacheDir =
            _core == null && (_cacheDir == null || _cacheDir!.isEmpty);
        final needDeviceId =
            _core == null && (_deviceId == null || _deviceId!.isEmpty);
        // 首次启动时先完成一项安全存储读取，避免 Android 密钥库首次初始化被多项同时读取打断。
        final savedLanguage = !skipSettingsReads
            ? await credentials.readLanguage()
            : null;
        final results = await Future.wait<Object?>([
          if (!skipSettingsReads) credentials.readTheme() else Future.value(null),
          if (!skipSettingsReads) credentials.readThemeStyle() else Future.value(null),
          if (!skipSettingsReads) credentials.readAccent() else Future.value(null),
          if (!skipSettingsReads) credentials.readPreferences() else Future.value(null),
          if (needCacheDir) _resolveSupportDirectory() else Future.value(null),
          if (needDeviceId) credentials.deviceId() else Future.value(null),
          if (_vault == null) credentials.readAccounts() else Future.value(_vault),
        ]);
        if (_disposed) return;
        if (!skipSettingsReads) {
          locale = Locale(savedLanguage ?? locale.languageCode);
          final savedTheme = results[0] as String?;
          theme = AppTheme.values.asNameMap()[savedTheme] ?? theme;
          final savedStyle = results[1] as String?;
          themeStyle = TgThemeStyle.values.asNameMap()[savedStyle] ?? themeStyle;
          final savedAccent = results[2] as String?;
          accent = TgAccent.values.asNameMap()[savedAccent] ?? accent;
          preferences = _decodePreferences(results[3] as String?);
        }
        if (_core == null) {
          final cacheDir =
              (_cacheDir != null && _cacheDir!.isNotEmpty)
              ? _cacheDir!
              : (results[4]! as Directory).path;
          final baseDevice =
              (_deviceId != null && _deviceId!.isNotEmpty)
              ? _deviceId!
              : (results[5]! as String);
          _cacheDir = cacheDir;
          _deviceId = baseDevice;
          final device = detachedWindow ? '${baseDevice}_win_$pid' : baseDevice;
          if (_disposed) return;
          late final YhClient core;
          try {
            core = await YhClient.createAsync({
              'device_id': device,
              'platform': Platform.operatingSystem,
              'cache_dir': cacheDir,
            });
          } on ClientError {
            rethrow;
          } catch (e) {
            throw ClientError('coreLoad', '无法加载应用核心库，请重新安装后重试（$e）');
          }
          if (_disposed) {
            core.dispose();
            return;
          }
          client = core;
        }
        _vault ??= results[6] as AccountVault?;
        if (!detachedWindow) {
          unawaited(_syncNetworkTimeouts(preferences));
        }
        unawaited(_syncAntiRecall(preferences));
        await _restoreSaved();
        _publishDetachedSnapshot();
      } on ClientError catch (e) {
        phase = AppPhase.error;
        error = e.message;
      } catch (e) {
        phase = AppPhase.error;
        error = '无法读取此设备的安全存储或应用目录，请重试（$e）';
      }
    });
  }


  Future<Directory> _resolveSupportDirectory() async {
    try {
      return await getApplicationSupportDirectory();
    } catch (_) {
      final androidDirs =
          await NotificationService.instance.resolveAndroidDirectories();
      final support = androidDirs?['support'] ?? androidDirs?['cache'];
      if (support != null && support.isNotEmpty) {
        final dir = Directory(support);
        if (!await dir.exists()) await dir.create(recursive: true);
        return dir;
      }
      rethrow;
    }
  }

  Future<void> authenticated(Map<String, dynamic> response) async {
    await _changeAccount(() => _acceptSession(response));
  }

  Future<void> switchAccount(String id) async {
    if (id == activeAccountId) return;
    await _changeAccount(() async {
      final session = _vault?.sessions[id];
      if (session == null) return;
      if (_shouldLockInstance && !await instanceLock.tryAcquire(id)) {
        throw const ClientError('accountInUse', '该账号已在另一个窗口中打开');
      }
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

  /// 从冲突引导页切换到另一个未在运行中的已保存账号。
  Future<void> openAccountFromConflict(String id) async {
    await _changeAccount(() async {
      final session = _vault?.sessions[id];
      if (session == null) return;
      if (_shouldLockInstance && !await instanceLock.tryAcquire(id)) {
        await _refreshLockedAccounts();
        warning.value = '该账号已在另一个窗口中打开';
        return;
      }
      conflictAccountId = null;
      await _restore(session.token, id);
    });
  }

  /// 从冲突引导页进入登录新账号流程。
  void startLoginFromConflict() {
    if (_disposed) return;
    phase = AppPhase.login;
    _notify();
  }

  /// 重新检测原账号是否已在其他窗口关闭。
  Future<void> recheckAccountConflict() async {
    await _changeAccount(() async {
      await _restoreSaved();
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

  /// 更新聊天字号、气泡圆角、通知或动画等本地设置，并同步保存到本机存储。
  /// 保存新的界面与交互偏好对象，立即刷新界面并写入本地安全存储。
  Future<void> applyPreferences(TgPreferencesData next) async {
    if (next == preferences) return;
    final timeoutsChanged =
        next.connectTimeoutSec != preferences.connectTimeoutSec ||
        next.keepaliveTimeoutSec != preferences.keepaliveTimeoutSec;
    final antiRecallChanged = next.antiRecall != preferences.antiRecall;
    preferences = next;
    _notify();
    if (timeoutsChanged) unawaited(_syncNetworkTimeouts(next));
    if (antiRecallChanged) unawaited(_syncAntiRecall(next));
    try {
      await credentials.savePreferences(jsonEncode(exportPreferencesJson()));
    } catch (_) {
      // 安全存储暂不可用时保留当前内存配置，避免阻断操作。
    }
  }

  Future<void> updatePreferences({
    double? messageTextSize,
    double? bubbleRadius,
    bool? sendWithEnter,
    bool? doubleClickReply,
    bool? showQuickReplyButton,
    bool? largeEmoji,
    bool? replaceEmoji,
    bool? use24HourTime,
    bool? compactChatList,
    bool? desktopNotifications,
    bool? notifyPrivate,
    bool? notifyGroups,
    bool? notifyBots,
    bool? showNotificationName,
    bool? inAppPreview,
    bool? inAppSounds,
    String? customNotificationSound,
    bool? flashTaskbar,
    bool? inAppVibrate,
    bool? useNativeNotifications,
    String? notificationCorner,
    int? notificationMaxCount,
    bool? countMutedUnread,
    bool? countUnreadChats,
    bool? confirmBeforeOpenLinks,
    bool? antiRecall,
    bool? autoDownloadPhotos,
    bool? autoDownloadVideos,
    bool? autoDownloadFiles,
    bool? autoPlayMedia,
    bool? loopAnimatedStickers,
    bool? showTrayIcon,
    bool? closeToTray,
    double? interfaceScale,
    bool? reduceAnimations,
    bool? powerSavingMode,
    int? connectTimeoutSec,
    int? keepaliveTimeoutSec,
    String? preferredMicId,
    bool? alignMessagesLeftWide,
    String? chatWallpaperUrl,
  }) => applyPreferences(
    preferences.copyWith(
      messageTextSize: messageTextSize,
      bubbleRadius: bubbleRadius,
      sendWithEnter: sendWithEnter,
      doubleClickReply: doubleClickReply,
      showQuickReplyButton: showQuickReplyButton,
      largeEmoji: largeEmoji,
      replaceEmoji: replaceEmoji,
      use24HourTime: use24HourTime,
      compactChatList: compactChatList,
      desktopNotifications: desktopNotifications,
      notifyPrivate: notifyPrivate,
      notifyGroups: notifyGroups,
      notifyBots: notifyBots,
      showNotificationName: showNotificationName,
      inAppPreview: inAppPreview,
      inAppSounds: inAppSounds,
      customNotificationSound: customNotificationSound,
      flashTaskbar: flashTaskbar,
      inAppVibrate: inAppVibrate,
      useNativeNotifications: useNativeNotifications,
      notificationCorner: notificationCorner,
      notificationMaxCount: notificationMaxCount,
      countMutedUnread: countMutedUnread,
      countUnreadChats: countUnreadChats,
      confirmBeforeOpenLinks: confirmBeforeOpenLinks,
      antiRecall: antiRecall,
      autoDownloadPhotos: autoDownloadPhotos,
      autoDownloadVideos: autoDownloadVideos,
      autoDownloadFiles: autoDownloadFiles,
      autoPlayMedia: autoPlayMedia,
      loopAnimatedStickers: loopAnimatedStickers,
      showTrayIcon: showTrayIcon,
      closeToTray: closeToTray,
      interfaceScale: interfaceScale,
      reduceAnimations: reduceAnimations,
      powerSavingMode: powerSavingMode,
      connectTimeoutSec: connectTimeoutSec,
      keepaliveTimeoutSec: keepaliveTimeoutSec,
      preferredMicId: preferredMicId,
      alignMessagesLeftWide: alignMessagesLeftWide,
      chatWallpaperUrl: chatWallpaperUrl,
    ),
  );

  Future<void> _syncNetworkTimeouts(TgPreferencesData prefs) async {
    final active = client;
    if (active == null) return;
    try {
      await active.request('setNetworkTimeouts', {
        'connectTimeoutSec': prefs.connectTimeoutSec,
        'keepaliveTimeoutSec': prefs.keepaliveTimeoutSec,
      });
    } catch (_) {
      // 尚未登录或测试替身不支持时跳过。
    }
  }

  /// 清空本机聊天记录中全部已撤回消息，并返回清理条数。
  Future<void> _syncAntiRecall(TgPreferencesData prefs) async {
    final active = client;
    if (active == null) return;
    try {
      await active.request('setAntiRecall', {'enabled': prefs.antiRecall});
    } catch (_) {
      // 尚未登录或测试替身不支持时跳过。
    }
  }

  static final ValueNotifier<int> recalledPurgeVersion = ValueNotifier<int>(0);

  Future<int> countRecalledMessages() async {
    final active = client;
    if (active == null) return 0;
    try {
      final result = await active.request('countRecalledMessages', const {});
      return (result['count'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<int> purgeRecalledMessages() async {
    final active = client;
    if (active == null) return 0;
    final result = await active.request('purgeRecalledMessages', const {});
    recalledPurgeVersion.value++;
    return (result['removed'] as num?)?.toInt() ?? 0;
  }

  /// 将全部本地设置恢复为 Telegram 默认值。
  Future<void> resetPreferences() =>
      applyPreferences(const TgPreferencesData());

  /// 仅将通知与声音相关开关恢复为默认值。
  Future<void> resetNotificationPreferences() => updatePreferences(
    desktopNotifications: true,
    notifyPrivate: true,
    notifyGroups: true,
    notifyBots: true,
    showNotificationName: true,
    inAppPreview: true,
    inAppSounds: true,
    customNotificationSound: '',
    flashTaskbar: true,
    inAppVibrate: true,
    useNativeNotifications: false,
    notificationCorner: 'bottomRight',
    notificationMaxCount: 3,
    countMutedUnread: false,
    countUnreadChats: false,
  );

  Map<String, dynamic> exportPreferencesJson() => preferences.toJson();

  static TgPreferencesData _decodePreferences(String? raw) {
    if (raw == null || raw.isEmpty) return const TgPreferencesData();
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return const TgPreferencesData();
      return TgPreferencesData.fromJson(map);
    } catch (_) {
      return const TgPreferencesData();
    }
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

  void _publishDetachedSnapshot() {
    if (detachedWindow || _disposed) return;
    latestDetachedSnapshot = (
      locale: locale.languageCode,
      theme: theme.name,
      themeStyle: themeStyle?.name,
      accent: accent.name,
      prefsJson: jsonEncode(exportPreferencesJson()),
      deviceId: _deviceId,
      cacheDir: _cacheDir,
      accountId: activeAccountId,
      userName: user?['name'] as String?,
      userAvatar: user?['avatarUrl'] as String?,
    );
  }

  void _notify() {
    if (!_disposed) {
      _publishDetachedSnapshot();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(instanceLock.release());
    _disposed = true;
    unawaited(_subscription?.cancel());
    _core?.dispose();
    warning.dispose();
    super.dispose();
  }
}
