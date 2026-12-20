import 'package:flutter/widgets.dart';

/// 应用级界面、消息、通知、隐私、存储与桌面集成偏好，改动后即时生效并随备份保存。
class TgPreferencesData {
  const TgPreferencesData({
    this.messageTextSize = 16.0,
    this.bubbleRadius = 16.0,
    this.sendWithEnter = true,
    this.doubleClickReply = true,
    this.showQuickReplyButton = true,
    this.largeEmoji = true,
    this.replaceEmoji = true,
    this.use24HourTime = true,
    this.compactChatList = false,
    this.desktopNotifications = true,
    this.notifyPrivate = true,
    this.notifyGroups = true,
    this.notifyBots = true,
    this.showNotificationName = true,
    this.inAppPreview = true,
    this.inAppSounds = true,
    this.customNotificationSound = '',
    this.flashTaskbar = true,
    this.inAppVibrate = true,
    this.useNativeNotifications = false,
    this.notificationCorner = 'bottomRight',
    this.notificationMaxCount = 3,
    this.countMutedUnread = false,
    this.countUnreadChats = false,
    this.confirmBeforeOpenLinks = true,
    this.antiRecall = false,
    this.autoDownloadPhotos = true,
    this.autoDownloadVideos = true,
    this.autoDownloadFiles = false,
    this.autoPlayMedia = true,
    this.loopAnimatedStickers = true,
    this.showTrayIcon = true,
    this.closeToTray = true,
    this.interfaceScale = 1.0,
    this.reduceAnimations = false,
    this.powerSavingMode = false,
    this.connectTimeoutSec = 20,
    this.keepaliveTimeoutSec = 90,
    this.preferredMicId = '',
    this.alignMessagesLeftWide = false,
    this.chatWallpaperUrl = '',
  });

  final double messageTextSize;
  final double bubbleRadius;
  final bool sendWithEnter;
  final bool doubleClickReply;
  final bool showQuickReplyButton;
  final bool largeEmoji;
  final bool replaceEmoji;
  final bool use24HourTime;
  final bool compactChatList;

  final bool desktopNotifications;
  final bool notifyPrivate;
  final bool notifyGroups;
  final bool notifyBots;
  final bool showNotificationName;
  final bool inAppPreview;
  final bool inAppSounds;
  final String customNotificationSound;
  final bool flashTaskbar;
  final bool inAppVibrate;
  final bool useNativeNotifications;
  final String notificationCorner;
  final int notificationMaxCount;
  final bool countMutedUnread;
  final bool countUnreadChats;

  final bool confirmBeforeOpenLinks;
  final bool antiRecall;

  final bool autoDownloadPhotos;
  final bool autoDownloadVideos;
  final bool autoDownloadFiles;
  final bool autoPlayMedia;
  final bool loopAnimatedStickers;

  final bool showTrayIcon;
  final bool closeToTray;
  final double interfaceScale;
  final bool reduceAnimations;
  final bool powerSavingMode;
  final int connectTimeoutSec;
  final int keepaliveTimeoutSec;
  final String preferredMicId;
  final bool alignMessagesLeftWide;
  final String chatWallpaperUrl;

  bool get animationsDisabled => reduceAnimations || powerSavingMode;

  TgPreferencesData copyWith({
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
  }) => TgPreferencesData(
    messageTextSize: (messageTextSize ?? this.messageTextSize).clamp(12.0, 22.0),
    bubbleRadius: (bubbleRadius ?? this.bubbleRadius).clamp(4.0, 20.0),
    sendWithEnter: sendWithEnter ?? this.sendWithEnter,
    doubleClickReply: doubleClickReply ?? this.doubleClickReply,
    showQuickReplyButton: showQuickReplyButton ?? this.showQuickReplyButton,
    largeEmoji: largeEmoji ?? this.largeEmoji,
    replaceEmoji: replaceEmoji ?? this.replaceEmoji,
    use24HourTime: use24HourTime ?? this.use24HourTime,
    compactChatList: compactChatList ?? this.compactChatList,
    desktopNotifications: desktopNotifications ?? this.desktopNotifications,
    notifyPrivate: notifyPrivate ?? this.notifyPrivate,
    notifyGroups: notifyGroups ?? this.notifyGroups,
    notifyBots: notifyBots ?? this.notifyBots,
    showNotificationName: showNotificationName ?? this.showNotificationName,
    inAppPreview: inAppPreview ?? this.inAppPreview,
    inAppSounds: inAppSounds ?? this.inAppSounds,
    customNotificationSound: customNotificationSound ?? this.customNotificationSound,
    flashTaskbar: flashTaskbar ?? this.flashTaskbar,
    inAppVibrate: inAppVibrate ?? this.inAppVibrate,
    useNativeNotifications:
        useNativeNotifications ?? this.useNativeNotifications,
    notificationCorner: notificationCorner ?? this.notificationCorner,
    notificationMaxCount:
        (notificationMaxCount ?? this.notificationMaxCount).clamp(1, 5),
    countMutedUnread: countMutedUnread ?? this.countMutedUnread,
    countUnreadChats: countUnreadChats ?? this.countUnreadChats,
    confirmBeforeOpenLinks:
        confirmBeforeOpenLinks ?? this.confirmBeforeOpenLinks,
    antiRecall: antiRecall ?? this.antiRecall,
    autoDownloadPhotos: autoDownloadPhotos ?? this.autoDownloadPhotos,
    autoDownloadVideos: autoDownloadVideos ?? this.autoDownloadVideos,
    autoDownloadFiles: autoDownloadFiles ?? this.autoDownloadFiles,
    autoPlayMedia: autoPlayMedia ?? this.autoPlayMedia,
    loopAnimatedStickers: loopAnimatedStickers ?? this.loopAnimatedStickers,
    showTrayIcon: showTrayIcon ?? this.showTrayIcon,
    closeToTray: closeToTray ?? this.closeToTray,
    interfaceScale: (interfaceScale ?? this.interfaceScale).clamp(0.75, 1.50),
    reduceAnimations: reduceAnimations ?? this.reduceAnimations,
    powerSavingMode: powerSavingMode ?? this.powerSavingMode,
    connectTimeoutSec:
        (connectTimeoutSec ?? this.connectTimeoutSec).clamp(5, 60),
    keepaliveTimeoutSec:
        (keepaliveTimeoutSec ?? this.keepaliveTimeoutSec).clamp(30, 300),
    preferredMicId: preferredMicId ?? this.preferredMicId,
    alignMessagesLeftWide:
        alignMessagesLeftWide ?? this.alignMessagesLeftWide,
    chatWallpaperUrl: chatWallpaperUrl ?? this.chatWallpaperUrl,
  );

  Map<String, dynamic> toJson() => {
    'messageTextSize': messageTextSize,
    'bubbleRadius': bubbleRadius,
    'sendWithEnter': sendWithEnter,
    'doubleClickReply': doubleClickReply,
    'showQuickReplyButton': showQuickReplyButton,
    'largeEmoji': largeEmoji,
    'replaceEmoji': replaceEmoji,
    'use24HourTime': use24HourTime,
    'compactChatList': compactChatList,
    'desktopNotifications': desktopNotifications,
    'notifyPrivate': notifyPrivate,
    'notifyGroups': notifyGroups,
    'notifyBots': notifyBots,
    'showNotificationName': showNotificationName,
    'inAppPreview': inAppPreview,
    'inAppSounds': inAppSounds,
    'customNotificationSound': customNotificationSound,
    'flashTaskbar': flashTaskbar,
    'inAppVibrate': inAppVibrate,
    'useNativeNotifications': useNativeNotifications,
    'notificationCorner': notificationCorner,
    'notificationMaxCount': notificationMaxCount,
    'countMutedUnread': countMutedUnread,
    'countUnreadChats': countUnreadChats,
    'confirmBeforeOpenLinks': confirmBeforeOpenLinks,
    'antiRecall': antiRecall,
    'autoDownloadPhotos': autoDownloadPhotos,
    'autoDownloadVideos': autoDownloadVideos,
    'autoDownloadFiles': autoDownloadFiles,
    'autoPlayMedia': autoPlayMedia,
    'loopAnimatedStickers': loopAnimatedStickers,
    'showTrayIcon': showTrayIcon,
    'closeToTray': closeToTray,
    'interfaceScale': interfaceScale,
    'reduceAnimations': reduceAnimations,
    'powerSavingMode': powerSavingMode,
    'connectTimeoutSec': connectTimeoutSec,
    'keepaliveTimeoutSec': keepaliveTimeoutSec,
    'preferredMicId': preferredMicId,
    'alignMessagesLeftWide': alignMessagesLeftWide,
    'chatWallpaperUrl': chatWallpaperUrl,
  };

  static TgPreferencesData fromJson(Map<String, dynamic> map) {
    bool flag(String k, bool fallback) => map[k] is bool ? map[k] as bool : fallback;
    final corner = map['notificationCorner'] as String? ?? 'bottomRight';
    const validCorners = {'bottomRight', 'topRight', 'bottomLeft', 'topLeft'};
    return TgPreferencesData(
      messageTextSize:
          ((map['messageTextSize'] as num?)?.toDouble() ?? 16.0).clamp(12.0, 22.0),
      bubbleRadius:
          ((map['bubbleRadius'] as num?)?.toDouble() ?? 16.0).clamp(4.0, 20.0),
      sendWithEnter: flag('sendWithEnter', true),
      doubleClickReply: flag('doubleClickReply', true),
      showQuickReplyButton: flag('showQuickReplyButton', true),
      largeEmoji: flag('largeEmoji', true),
      replaceEmoji: flag('replaceEmoji', true),
      use24HourTime: flag('use24HourTime', true),
      compactChatList: flag('compactChatList', false),
      desktopNotifications: flag('desktopNotifications', true),
      notifyPrivate: flag('notifyPrivate', true),
      notifyGroups: flag('notifyGroups', true),
      notifyBots: flag('notifyBots', true),
      showNotificationName: flag('showNotificationName', true),
      inAppPreview: flag('inAppPreview', true),
      inAppSounds: flag('inAppSounds', true),
      customNotificationSound: (map['customNotificationSound'] as String?) ?? '',
      flashTaskbar: flag('flashTaskbar', true),
      inAppVibrate: flag('inAppVibrate', true),
      useNativeNotifications: flag('useNativeNotifications', false),
      notificationCorner: validCorners.contains(corner) ? corner : 'bottomRight',
      notificationMaxCount:
          ((map['notificationMaxCount'] as num?)?.toInt() ?? 3).clamp(1, 5),
      countMutedUnread: flag('countMutedUnread', false),
      countUnreadChats: flag('countUnreadChats', false),
      confirmBeforeOpenLinks: flag('confirmBeforeOpenLinks', true),
      antiRecall: flag('antiRecall', false),
      autoDownloadPhotos: flag('autoDownloadPhotos', true),
      autoDownloadVideos: flag('autoDownloadVideos', true),
      autoDownloadFiles: flag('autoDownloadFiles', false),
      autoPlayMedia: flag('autoPlayMedia', true),
      loopAnimatedStickers: flag('loopAnimatedStickers', true),
      showTrayIcon: flag('showTrayIcon', true),
      closeToTray: flag('closeToTray', true),
      interfaceScale:
          ((map['interfaceScale'] as num?)?.toDouble() ?? 1.0).clamp(0.75, 1.50),
      reduceAnimations: flag('reduceAnimations', false),
      powerSavingMode: flag('powerSavingMode', false),
      connectTimeoutSec:
          ((map['connectTimeoutSec'] as num?)?.toInt() ?? 20).clamp(5, 60),
      keepaliveTimeoutSec:
          ((map['keepaliveTimeoutSec'] as num?)?.toInt() ?? 90).clamp(30, 300),
      preferredMicId: (map['preferredMicId'] as String?) ?? '',
      alignMessagesLeftWide: flag('alignMessagesLeftWide', false),
      chatWallpaperUrl: (map['chatWallpaperUrl'] as String?) ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TgPreferencesData &&
      messageTextSize == other.messageTextSize &&
      bubbleRadius == other.bubbleRadius &&
      sendWithEnter == other.sendWithEnter &&
      doubleClickReply == other.doubleClickReply &&
      showQuickReplyButton == other.showQuickReplyButton &&
      largeEmoji == other.largeEmoji &&
      replaceEmoji == other.replaceEmoji &&
      use24HourTime == other.use24HourTime &&
      compactChatList == other.compactChatList &&
      desktopNotifications == other.desktopNotifications &&
      notifyPrivate == other.notifyPrivate &&
      notifyGroups == other.notifyGroups &&
      notifyBots == other.notifyBots &&
      showNotificationName == other.showNotificationName &&
      inAppPreview == other.inAppPreview &&
      inAppSounds == other.inAppSounds &&
      customNotificationSound == other.customNotificationSound &&
      flashTaskbar == other.flashTaskbar &&
      inAppVibrate == other.inAppVibrate &&
      useNativeNotifications == other.useNativeNotifications &&
      notificationCorner == other.notificationCorner &&
      notificationMaxCount == other.notificationMaxCount &&
      countMutedUnread == other.countMutedUnread &&
      countUnreadChats == other.countUnreadChats &&
      confirmBeforeOpenLinks == other.confirmBeforeOpenLinks &&
      antiRecall == other.antiRecall &&
      autoDownloadPhotos == other.autoDownloadPhotos &&
      autoDownloadVideos == other.autoDownloadVideos &&
      autoDownloadFiles == other.autoDownloadFiles &&
      autoPlayMedia == other.autoPlayMedia &&
      loopAnimatedStickers == other.loopAnimatedStickers &&
      showTrayIcon == other.showTrayIcon &&
      closeToTray == other.closeToTray &&
      interfaceScale == other.interfaceScale &&
      reduceAnimations == other.reduceAnimations &&
      powerSavingMode == other.powerSavingMode &&
      connectTimeoutSec == other.connectTimeoutSec &&
      keepaliveTimeoutSec == other.keepaliveTimeoutSec &&
      preferredMicId == other.preferredMicId &&
      alignMessagesLeftWide == other.alignMessagesLeftWide &&
      chatWallpaperUrl == other.chatWallpaperUrl;

  @override
  int get hashCode => Object.hashAll([
    messageTextSize,
    bubbleRadius,
    sendWithEnter,
    doubleClickReply,
    showQuickReplyButton,
    largeEmoji,
    replaceEmoji,
    use24HourTime,
    compactChatList,
    desktopNotifications,
    notifyPrivate,
    notifyGroups,
    notifyBots,
    showNotificationName,
    inAppPreview,
    inAppSounds,
    customNotificationSound,
    flashTaskbar,
    inAppVibrate,
    useNativeNotifications,
    notificationCorner,
    notificationMaxCount,
    countMutedUnread,
    countUnreadChats,
    confirmBeforeOpenLinks,
    antiRecall,
    autoDownloadPhotos,
    autoDownloadVideos,
    autoDownloadFiles,
    autoPlayMedia,
    loopAnimatedStickers,
    showTrayIcon,
    closeToTray,
    interfaceScale,
    reduceAnimations,
    powerSavingMode,
    connectTimeoutSec,
    keepaliveTimeoutSec,
    preferredMicId,
    alignMessagesLeftWide,
    chatWallpaperUrl,
  ]);
}

/// 向下共享聊天字号、气泡圆角与交互偏好；无祖先时回退到 Telegram 默认值。
class TgPreferences extends InheritedTheme {
  const TgPreferences({
    required this.data,
    required super.child,
    super.key,
  });

  final TgPreferencesData data;

  static TgPreferencesData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TgPreferences>()?.data ??
      const TgPreferencesData();

  /// 仅读取当前偏好而不建立依赖关系，避免在事件回调或监听函数中引起依赖释放异常。
  static TgPreferencesData readOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TgPreferences>()?.data ??
      const TgPreferencesData();

  @override
  Widget wrap(BuildContext context, Widget child) =>
      TgPreferences(data: data, child: child);

  @override
  bool updateShouldNotify(TgPreferences oldWidget) => data != oldWidget.data;
}
