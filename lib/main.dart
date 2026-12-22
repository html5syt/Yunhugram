import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:fvp/fvp.dart' as fvp;
import 'app/app.dart';
import 'app/controller.dart';
import 'core/deep_link.dart';
import 'core/system_ui.dart';
import 'features/live/detached_live_window.dart';
import 'features/messages/media/desktop_media_window.dart';
import 'ui/theme/window_chrome.dart';

/// 系统插件与 Dart FFI 初始化后，按启动参数打开独立媒体查看器、独立对话窗口或主应用。
void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    fvp.registerWith(
      options: {
        'video.decoders': [
          'D3D11',
          'DXVA',
          'VT',
          'AMediaCodec',
          'VAAPI',
          'FFmpeg',
        ],
        'lowLatency': 1,
      },
    );
  } catch (_) {}
  unawaited(initializeDateFormatting());
  unawaited(TgSystemUi.restoreNormalBars());
  final mediaPayload = parseMediaViewerArg(args);
  if (mediaPayload != null) {
    runApp(DesktopMediaViewerApp(payload: mediaPayload));
    return;
  }
  final liveLaunch = parseDetachedLiveLaunchArg(args);
  if (liveLaunch != null) {
    runApp(DetachedLiveWindowApp(launch: liveLaunch));
    return;
  }
  final detachedLaunch = parseDetachedChatLaunchArg(args);
  if (detachedLaunch == null) {
    YunhuDeepLinkBridge.instance.initialize(args);
  }
  final detachedPeer = detachedLaunch?.peer;
  final controller = AppController(
    enforceInstanceLock: detachedPeer == null,
    detachedWindow: detachedPeer != null,
    initialLocale: detachedLaunch?.locale,
    initialTheme: detachedLaunch?.theme,
    initialThemeStyle: detachedLaunch?.themeStyle,
    initialAccent: detachedLaunch?.accent,
    initialPrefsJson: detachedLaunch?.prefsJson,
    initialDeviceId: detachedLaunch?.deviceId,
    initialCacheDir: detachedLaunch?.cacheDir,
    initialAccountId: detachedLaunch?.accountId,
    initialUserName: detachedLaunch?.userName,
    initialUserAvatar: detachedLaunch?.userAvatar,
  );
  runApp(YunhugramApp(controller: controller, detachedPeer: detachedPeer));
  unawaited(controller.initialize());
}
