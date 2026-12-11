import 'dart:async';
import 'package:flutter/widgets.dart';
import 'app/app.dart';
import 'app/controller.dart';
import 'ui/theme/window_chrome.dart';

/// 系统插件与 Dart FFI 初始化后，按真实登录状态选择页面；支持独立对话窗口启动参数。
void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  final detachedPeer = parseDetachedChatArg(args);
  final controller = AppController();
  runApp(YunhugramApp(controller: controller, detachedPeer: detachedPeer));
  unawaited(controller.initialize());
}
