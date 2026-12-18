import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu.dart';
import '../../ui/controls/peer_heading.dart';
import '../../ui/desktop/desktop_icon_button.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';

/// 复刻 Telegram Desktop 54 像素历史顶栏：标题、副标题、右侧搜索/资料栏/更多操作。
class ChatDesktopHeader extends StatelessWidget {
  const ChatDesktopHeader({
    required this.peer,
    required this.backLabel,
    this.subtitle = '',
    this.strings,
    this.infoOpen = false,
    this.onBack,
    this.onInfo,
    this.onSearch,
    this.onVideoChat,
    this.onMore,
    this.onRefresh,
    super.key,
  });

  static const height = TgDesktopHistoryGeometry.height;

  final Peer peer;
  final String backLabel, subtitle;
  final Strings? strings;
  final bool infoOpen;
  final VoidCallback? onBack, onInfo, onSearch, onRefresh;
  final ValueChanged<BuildContext>? onVideoChat;
  final ValueChanged<BuildContext>? onMore;

  Widget _clickable(Widget child) => onInfo == null
      ? child
      : Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onInfo,
            child: child,
          ),
        );

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final colors = palette.desktopHeader;
    final back = onBack;
    final hasMore = onMore != null || onRefresh != null || onInfo != null;
    final hasActions =
        onSearch != null || onVideoChat != null || onInfo != null || hasMore;
    final trailingWidth = hasActions
        ? (onSearch != null ? 40.0 : 0.0) +
              (onVideoChat != null ? 40.0 : 0.0) +
              (onInfo != null ? 40.0 : 0.0) +
              (hasMore ? 40.0 : 0.0) +
              4.0
        : 0.0;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _clickable(
            TgPeerHeading(
              id: peer.key,
              title: peer.title,
              subtitle: subtitle,
              avatar: peer.avatar,
              trailingInset: trailingWidth,
              style: back == null
                  ? TgPeerHeadingStyle.desktopSplit
                  : TgPeerHeadingStyle.desktopSingle,
            ),
          ),
          if (back != null)
            PositionedDirectional(
              top: 0,
              bottom: 0,
              start: 0,
              width: TgDesktopHistoryGeometry.backWidth,
              child: TgDesktopIconButton(
                label: backLabel,
                onTap: back,
                icon: const AssetImage('assets/telegram/info_back.png'),
                iconBounds: const Rect.fromLTWH(11, 11, 32, 32),
                pressBounds: const Rect.fromLTWH(6, 6, 42, 42),
                color: colors.back,
                hoverColor: colors.backHover,
                pressColor: colors.backPressed,
              ),
            ),
          if (hasActions)
            PositionedDirectional(
              top: 0,
              bottom: 0,
              end: 4,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onSearch != null)
                    _HeaderActionButton(
                      width: 40,
                      label: strings?.call('chatSearch') ?? '搜索',
                      icon: _HeaderIcon.search,
                      color: colors.back,
                      hoverColor: colors.backHover,
                      onTap: onSearch!,
                    ),
                  if (onVideoChat != null)
                    Builder(
                      builder: (anchor) => _HeaderActionButton(
                        key: const ValueKey('header_video_chat'),
                        width: 40,
                        label: strings?.call('liveVideoChat') ?? '视频聊天',
                        icon: _HeaderIcon.videoChat,
                        color: colors.back,
                        hoverColor: colors.backHover,
                        onTap: () => onVideoChat!(anchor),
                      ),
                    ),
                  if (onInfo != null)
                    _HeaderActionButton(
                      width: 40,
                      label: strings?.call('chatInfoPanel') ?? '资料',
                      icon: _HeaderIcon.sidebar,
                      color: infoOpen ? palette.accentText : colors.back,
                      hoverColor: infoOpen ? palette.accentText : colors.backHover,
                      onTap: onInfo!,
                    ),
                  if (hasMore)
                    Builder(
                      builder: (anchor) => _HeaderActionButton(
                        width: 40,
                        label: strings?.call('more') ?? '更多',
                        icon: _HeaderIcon.more,
                        color: colors.back,
                        hoverColor: colors.backHover,
                        onTap: () => onMore != null ? onMore!(anchor) : _openMore(anchor),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openMore(BuildContext anchor) async {
    final s = strings;
    final items = <TgMenuItem>[
      if (onInfo != null)
        TgMenuItem('info', s?.call('info') ?? '信息', 'msg_openprofile'),
      if (onRefresh != null)
        TgMenuItem(
          'refresh',
          s?.call('refresh') ?? '刷新',
          'ic_ab_other',
          desktopIcon: 'reload',
        ),
    ];
    if (items.isEmpty) return;
    final picked = await showTgMenu(
      anchor,
      items,
      label: s?.call('more') ?? '更多',
    );
    if (picked == 'info') onInfo?.call();
    if (picked == 'refresh') onRefresh?.call();
  }
}

enum _HeaderIcon { search, videoChat, sidebar, more }

class _HeaderActionButton extends StatefulWidget {
  const _HeaderActionButton({
    required this.width,
    required this.label,
    required this.icon,
    required this.color,
    required this.hoverColor,
    required this.onTap,
    super.key,
  });

  final double width;
  final String label;
  final _HeaderIcon icon;
  final Color color, hoverColor;
  final VoidCallback onTap;

  @override
  State<_HeaderActionButton> createState() => _HeaderActionButtonState();
}

class _HeaderActionButtonState extends State<_HeaderActionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: SizedBox(
      width: widget.width,
      height: ChatDesktopHeader.height,
      child: TgButton(
        label: widget.label,
        padding: EdgeInsets.zero,
        radius: 20,
        onPressed: widget.onTap,
        child: Center(
          child: CustomPaint(
            size: const Size.square(20),
            painter: _HeaderIconPainter(
              widget.icon,
              _hovered ? widget.hoverColor : widget.color,
            ),
          ),
        ),
      ),
    ),
  );
}

class _HeaderIconPainter extends CustomPainter {
  const _HeaderIconPainter(this.icon, this.color);
  final _HeaderIcon icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..isAntiAlias = true
      ..color = color;
    switch (icon) {
      case _HeaderIcon.search:
        canvas.drawCircle(const Offset(8.5, 8.5), 6.2, stroke);
        canvas.drawLine(const Offset(13.2, 13.2), const Offset(17.5, 17.5), stroke);
      case _HeaderIcon.videoChat:
        // 对照 image.png 的 Telegram 语音/视频聊天气泡与三根声波柱图标。
        final bubble = Path()
          ..moveTo(4.2, 3.0)
          ..lineTo(15.8, 3.0)
          ..quadraticBezierTo(18.0, 3.0, 18.0, 5.2)
          ..lineTo(18.0, 12.6)
          ..quadraticBezierTo(18.0, 14.8, 15.8, 14.8)
          ..lineTo(8.8, 14.8)
          ..lineTo(5.6, 17.5)
          ..lineTo(5.6, 14.8)
          ..lineTo(4.2, 14.8)
          ..quadraticBezierTo(2.0, 14.8, 2.0, 12.6)
          ..lineTo(2.0, 5.2)
          ..quadraticBezierTo(2.0, 3.0, 4.2, 3.0)
          ..close();
        canvas.drawPath(bubble, stroke);
        canvas.drawLine(const Offset(7.0, 7.2), const Offset(7.0, 10.6), stroke);
        canvas.drawLine(const Offset(10.0, 5.8), const Offset(10.0, 12.0), stroke);
        canvas.drawLine(const Offset(13.0, 7.2), const Offset(13.0, 10.6), stroke);
      case _HeaderIcon.sidebar:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2, 3, 16, 14),
            const Radius.circular(2.5),
          ),
          stroke,
        );
        canvas.drawLine(const Offset(12.5, 3), const Offset(12.5, 17), stroke);
      case _HeaderIcon.more:
        for (final y in [4.5, 10.0, 15.5]) {
          canvas.drawCircle(Offset(10, y), 1.4, fill);
        }
    }
  }

  @override
  bool shouldRepaint(_HeaderIconPainter old) =>
      old.icon != icon || old.color != color;
}
