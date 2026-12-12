import 'dart:convert';

import '../../../app/controller.dart';
import '../../../core/account_vault.dart';
import '../../../core/client.dart';
import '../../../ui/theme/theme.dart';
import '../../home/folders/store.dart';

/// 分类保留独立版本，文件只在加密后交给系统保存。
enum BackupPart { preferences, chats, accounts }

class BackupData {
  BackupData(this._body);
  final Map<String, dynamic> _body;

  factory BackupData.decode(String text) {
    final data = jsonDecode(text);
    if (data is! Map<String, dynamic> || data['version'] != 1) {
      throw const FormatException();
    }
    final backup = BackupData(data);
    if (backup.parts.isEmpty) throw const FormatException();
    return backup;
  }

  Set<BackupPart> get parts => {
    for (final part in BackupPart.values)
      if (_body.containsKey(part.name)) part,
  };
}

/// 始终使用打开页面时绑定的账号，不让慢操作跨账号写入。
class BackupService {
  BackupService(this.app, this.folders)
    : _client = app.client!,
      _generation = app.generation;

  final AppController app;
  final ChatFolderStore folders;
  final CoreClient _client;
  final int _generation;

  void _checkAccount() {
    if (app.generation != _generation ||
        app.activeAccountId != folders.accountId) {
      throw SessionClient.changed;
    }
  }

  Future<String> export(Set<BackupPart> parts, String password) async {
    _checkAccount();
    final data = <String, dynamic>{'version': 1};
    if (parts.contains(BackupPart.preferences)) {
      data['preferences'] = {
        'language': app.locale.languageCode,
        'theme': app.theme.name,
        'accent': app.accent.name,
        if (app.themeStyle != null) 'themeStyle': app.themeStyle!.name,
        ...app.exportPreferencesJson(),
      };
    }
    if (parts.contains(BackupPart.accounts)) {
      data['accounts'] = app.accountBackup.encode();
    }
    if (parts.contains(BackupPart.chats)) {
      await folders.ready;
      _checkAccount();
      if (!folders.loaded || folders.busy) throw StateError('folders');
      final result = await _client.request('exportMessageHistory');
      data['chats'] = {
        'owner': folders.accountId,
        'folders': ChatFolderStore.encode(folders.folders),
        'history': result['history'],
      };
    }
    final result = await _client.request('sealBackup', {
      'password': password,
      'data': jsonEncode(data),
    });
    _checkAccount();
    return result['data'] as String;
  }

  Future<BackupData> decrypt(String file, String password) async {
    final result = await _client.request('openBackup', {
      'password': password,
      'data': file,
    });
    _checkAccount();
    return BackupData.decode(result['data'] as String);
  }

  Future<void> restore(BackupData backup, Set<BackupPart> parts) async {
    _checkAccount();
    final body = backup._body;
    final accounts = parts.contains(BackupPart.accounts)
        ? AccountVault.decode(body['accounts'] as String)
        : null;
    final prefs = parts.contains(BackupPart.preferences)
        ? _preferences(body['preferences'] as Map<String, dynamic>)
        : null;
    List<ChatFolder>? importedFolders;
    Object? history;
    if (parts.contains(BackupPart.chats)) {
      final chat = body['chats'] as Map<String, dynamic>;
      if (chat['owner'] != folders.accountId) {
        throw const ClientError('backupOwner', '请切换到备份中的聊天账号后再导入');
      }
      importedFolders = ChatFolderStore.decode(chat['folders'] as String);
      history = chat['history'];
      await folders.ready;
      _checkAccount();
      if (!folders.loaded || folders.busy) throw StateError('folders');
      await _client.request('validateMessageHistory', {'history': history});
    }
    _checkAccount();
    if (importedFolders != null) {
      await _client.request('importMessageHistory', {'history': history});
      _checkAccount();
      await folders.replace(importedFolders);
    }
    if (prefs != null) {
      _checkAccount();
      await app.setLanguage(prefs.language);
      if (prefs.themeStyle != null) {
        await app.setThemeStyle(prefs.themeStyle!);
      }
      await app.setTheme(prefs.theme);
      await app.setAccent(prefs.accent);
      await app.updatePreferences(
        messageTextSize: prefs.messageTextSize,
        bubbleRadius: prefs.bubbleRadius,
        sendWithEnter: prefs.sendWithEnter,
        inAppSounds: prefs.inAppSounds,
        inAppPreview: prefs.inAppPreview,
        desktopNotifications: prefs.desktopNotifications,
        reduceAnimations: prefs.reduceAnimations,
        autoPlayMedia: prefs.autoPlayMedia,
      );
    }
    if (accounts != null) {
      await app.restoreAccountBackup(accounts, _generation);
    }
  }
}

({
  String language,
  AppTheme theme,
  TgThemeStyle? themeStyle,
  TgAccent accent,
  double? messageTextSize,
  double? bubbleRadius,
  bool? sendWithEnter,
  bool? inAppSounds,
  bool? inAppPreview,
  bool? desktopNotifications,
  bool? reduceAnimations,
  bool? autoPlayMedia,
}) _preferences(Map<String, dynamic> data) {
  final String language = data['language'] as String;
  final theme = AppTheme.values.asNameMap()[data['theme']];
  final accent = TgAccent.values.asNameMap()[data['accent']];
  if ((language != 'zh' && language != 'en') ||
      theme == null ||
      accent == null) {
    throw const FormatException();
  }
  return (
    language: language,
    theme: theme,
    themeStyle: TgThemeStyle.values.asNameMap()[data['themeStyle']],
    accent: accent,
    messageTextSize: (data['messageTextSize'] as num?)?.toDouble(),
    bubbleRadius: (data['bubbleRadius'] as num?)?.toDouble(),
    sendWithEnter: data['sendWithEnter'] as bool?,
    inAppSounds: data['inAppSounds'] as bool?,
    inAppPreview: data['inAppPreview'] as bool?,
    desktopNotifications: data['desktopNotifications'] as bool?,
    reduceAnimations: data['reduceAnimations'] as bool?,
    autoPlayMedia: data['autoPlayMedia'] as bool?,
  );
}
