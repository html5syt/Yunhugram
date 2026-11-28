import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/bar.dart';
import '../../ui/composer.dart';
import '../../ui/theme.dart';
import '../home/models.dart';
import 'android_header.dart';
import 'controller.dart';
import 'history.dart';
import 'input_edge.dart';
import 'wallpaper.dart';
import 'wallpaper_edge.dart';
import 'wallpaper_edge_fade.dart';

/// 移动端完整页面、桌面右侧详情共用同一聊天实现。
class MessagePage extends StatefulWidget {
  const MessagePage({
    required this.client,
    required this.peer,
    required this.generation,
    required this.strings,
    this.onBack,
    this.onSent,
    super.key,
  });
  final CoreClient client;
  final Peer peer;
  final int generation;
  final Strings strings;
  final VoidCallback? onBack, onSent;

  static bool get usesWindowInsets =>
      defaultTargetPlatform == TargetPlatform.android;

  @override
  State<MessagePage> createState() => _MessagePageState();
}

class _MessagePageState extends State<MessagePage> {
  late final _model = MessageController(
    widget.client,
    widget.peer,
    widget.generation,
  )..load();
  final _input = TextEditingController();
  static const _transparent = Color(0x00000000);
  @override
  void dispose() {
    _model.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final draft = _input.text;
    if (await _model.send(draft) && mounted) {
      // 请求期间输入的新草稿留给下一条消息。
      if (_input.text == draft) _input.clear();
      widget.onSent?.call();
    }
  }

  Widget _desktopHeader(BuildContext context, double height) {
    final colors = TgTheme.of(context).bar;
    final leading = widget.onBack == null
        ? null
        : TgBarButton(
            'ic_ab_back',
            width: 56,
            height: height,
            label: widget.strings('back'),
            iconColor: colors.icon,
            onTap: widget.onBack!,
          );
    final title = Row(
      children: [
        TgAvatar(
          id: widget.peer.key,
          name: widget.peer.title,
          url: widget.peer.avatar,
          size: 42,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            widget.peer.title,
            style: Tg.text(18, color: colors.title, weight: FontWeight.w500),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
    return TgBar(height: height, leading: leading, title: title);
  }

  Widget _history(BuildContext context, {double topObstruction = 0}) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: MessageHistory(
      model: _model,
      strings: widget.strings,
      group: widget.peer.type == 2,
      topObstruction: topObstruction,
      input: ChatInputEdge(
        child: TgComposer(
          controller: _input,
          sending: _model.sending,
          hint: widget.strings('message'),
          sendLabel: widget.strings('send'),
          onSend: _send,
        ),
      ),
    ),
  );

  Widget _androidChat(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final height = window.shortestSide >= 600
        ? 58.0
        : window.width > window.height
        ? 48.0
        : Tg.barHeight;
    final statusBar = MediaQuery.paddingOf(context).top;
    final palette = TgTheme.of(context);
    // 负强度夜间壁纸使用黑色系统栏背板，与图案无关。
    final bars =
        (palette.brightness == Brightness.dark
                ? TgTheme.barsOn(const Color(0xff000000))
                : Tg.systemBars)
            .copyWith(
              statusBarColor: _transparent,
              systemNavigationBarColor: _transparent,
            );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: bars,
      child: ChatWallpaper(
        updates: _model.wallpaperUpdates,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _history(context, topObstruction: statusBar + height),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: ChatWallpaperEdge(
                edge: WallpaperFadeEdge.top,
                child: Padding(
                  padding: EdgeInsets.only(top: statusBar, bottom: 1),
                  child: ChatAndroidHeader(
                    height: height,
                    peer: widget.peer,
                    backLabel: widget.strings('back'),
                    onBack: widget.onBack,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MessagePage.usesWindowInsets
      ? _androidChat(context)
      : ColoredBox(
          color: TgTheme.of(context).groupedSurface,
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _desktopHeader(context, Tg.barHeight),
                Expanded(
                  child: ChatWallpaper(
                    updates: _model.wallpaperUpdates,
                    child: _history(context),
                  ),
                ),
              ],
            ),
          ),
        );
}
