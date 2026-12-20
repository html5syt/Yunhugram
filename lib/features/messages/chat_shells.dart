import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/glass/glass_sampling.dart';
import '../../ui/motion.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';
import '../live/group_call_bar.dart';
import '../live/live_active_bars.dart';
import 'android_header.dart';
import 'chat_search_bar.dart';
import 'selection_bar.dart';
import 'desktop_header.dart';
import 'info/chat_board.dart';
import 'wallpaper/desktop_wallpaper.dart';
import 'wallpaper/wallpaper.dart';

/// 群看板条出现或隐藏时的平滑展开过渡。
class ChatBoardTransition extends StatelessWidget {
  const ChatBoardTransition({required this.board, super.key});

  final Widget? board;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    switchInCurve: Curves.easeOutCubic,
    transitionBuilder: (child, animation) => SizeTransition(
      alignment: Alignment.topCenter,
      sizeFactor: animation,
      child: FadeTransition(opacity: animation, child: child),
    ),
    child: board,
  );
}

/// Android 聊天壳层，处理透明系统栏、聊天壁纸、玻璃顶栏、搜索条与顶部遮挡高度。
class AndroidChatShell extends StatelessWidget {
  const AndroidChatShell({
    required this.peer,
    required this.backLabel,
    required this.wallpaperUpdates,
    required this.board,
    required this.onInfo,
    required this.historyBuilder,
    this.subtitle = '',
    this.moreLabel = '',
    this.searching = false,
    this.selecting = false,
    this.searchBar,
    this.selectionBar,
    this.liveBanner,
    this.activeCallBar,
    this.onMore,
    this.onSearch,
    this.onBack,
    super.key,
  });

  static const _transparent = Color(0x00000000);

  final Peer peer;
  final String backLabel, subtitle, moreLabel;
  final bool searching, selecting;
  final Listenable wallpaperUpdates;
  final Widget? board, searchBar, selectionBar, liveBanner, activeCallBar;
  final VoidCallback? onBack, onSearch;
  final ValueChanged<BuildContext>? onMore;
  final VoidCallback onInfo;
  final Widget Function(BuildContext context, double topObstruction)
  historyBuilder;

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final height = window.shortestSide >= 600
        ? 58.0
        : window.width > window.height
        ? 48.0
        : Tg.barHeight;
    final statusBar = MediaQuery.paddingOf(context).top;
    final palette = TgTheme.of(context);
    // 夜间壁纸使用黑色系统栏背板，保持状态栏图标对比度。
    final bars =
        (palette.brightness == Brightness.dark
                ? TgTheme.barsOn(const Color(0xff000000))
                : Tg.systemBars)
            .copyWith(
              statusBarColor: _transparent,
              systemNavigationBarColor: _transparent,
            );
    final topObstruction =
        statusBar +
        height +
        (searching ? ChatSearchBar.height : 0) +
        (selecting ? ChatSelectionBar.height : 0) +
        (board == null ? 0 : ChatBoardBar.height) +
        (activeCallBar == null ? 0 : MobileActiveCallBar.height) +
        (liveBanner == null ? 0 : GroupCallBar.mobileCollapsedHeight);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: bars,
      child: TgGlassScene(
        child: ChatWallpaper(
          updates: wallpaperUpdates,
          child: Stack(
            fit: StackFit.expand,
            children: [
              historyBuilder(context, topObstruction),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: Padding(
                  padding: EdgeInsets.only(top: statusBar),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ChatAndroidHeader(
                        height: height,
                        peer: peer,
                        subtitle: subtitle,
                        moreLabel: moreLabel,
                        backLabel: backLabel,
                        onBack: onBack,
                        onInfo: onInfo,
                        onMore: onMore,
                        onSearch: onSearch,
                      ),
                      ?selectionBar,
                      ?searchBar,
                      ChatBoardTransition(board: board),
                      ?activeCallBar,
                      ChatBoardTransition(board: liveBanner),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 桌面端聊天壳层，对照 Telegram Desktop 组织顶栏、搜索条、右侧可滑出资料栏与消息区。
class DesktopChatShell extends StatelessWidget {
  const DesktopChatShell({
    required this.peer,
    required this.backLabel,
    required this.wallpaperUpdates,
    required this.board,
    required this.onInfo,
    required this.history,
    this.subtitle = '',
    this.strings,
    this.infoOpen = false,
    this.searchBar,
    this.selectionBar,
    this.liveBanner,
    this.rightSidebar,
    this.onBack,
    this.onSearch,
    this.onVideoChat,
    this.onMore,
    this.onRefresh,
    super.key,
  });

  final Peer peer;
  final String backLabel, subtitle;
  final Strings? strings;
  final bool infoOpen;
  final Listenable wallpaperUpdates;
  final Widget? board, searchBar, selectionBar, liveBanner, rightSidebar;
  final VoidCallback? onBack, onSearch, onRefresh;
  final ValueChanged<BuildContext>? onVideoChat, onMore;
  final VoidCallback onInfo;
  final Widget history;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final duration = TgMotion.of(context, TgMotion.sidebar);
    return ColoredBox(
      color: palette.desktopHeader.surface,
      child: SafeArea(
        bottom: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: DesktopChatWallpaper(
                updates: wallpaperUpdates,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Column(
                      children: [
                        ChatDesktopHeader(
                          peer: peer,
                          subtitle: subtitle,
                          strings: strings,
                          infoOpen: infoOpen,
                          backLabel: backLabel,
                          onBack: onBack,
                          onInfo: onInfo,
                          onSearch: onSearch,
                          onVideoChat: onVideoChat,
                          onMore: onMore,
                          onRefresh: onRefresh,
                        ),
                        ?selectionBar,
                        ?searchBar,
                        ChatBoardTransition(board: liveBanner),
                        ChatBoardTransition(board: board),
                        Expanded(child: history),
                      ],
                    ),
                    // 顶栏下方细阴影压在历史区域上方，不占用历史或顶栏高度。
                    PositionedDirectional(
                      start: onBack == null ? 1 : 0,
                      end: 0,
                      top: ChatDesktopHeader.height,
                      height: 1,
                      child: IgnorePointer(
                        child: ColoredBox(color: palette.desktopHeader.shadow),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ClipRect(
              child: AnimatedSize(
                duration: duration,
                curve: TgMotion.desktopEaseOut,
                alignment: AlignmentDirectional.centerStart,
                child: rightSidebar ?? const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
