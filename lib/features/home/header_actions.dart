part of 'toolbar.dart';

/// 联系人标题居中，搜索与排序共用右侧胶囊。
class _ContactsHeader extends StatelessWidget {
  const _ContactsHeader({
    required this.title,
    required this.search,
    required this.sort,
    required this.sortName,
    required this.onSearch,
    required this.onSort,
  });
  final String title, search, sort;
  final bool sortName;
  final VoidCallback onSearch, onSort;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return ColoredBox(
      color: palette.surface,
      child: SizedBox(
        height: Tg.barHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 94),
                child: TgBarTitle(title),
              ),
            ),
            PositionedDirectional(
              end: 9,
              top: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.groupedSurface,
                  borderRadius: const BorderRadius.all(Radius.circular(20)),
                  border: Border.all(color: palette.divider, width: .5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TgBarButton(
                      'msg_search',
                      label: search,
                      onTap: onSearch,
                      width: 40,
                      height: 40,
                    ),
                    SizedBox.square(
                      dimension: 40,
                      child: TgButton(
                        padding: EdgeInsets.zero,
                        label: sort,
                        radius: 20,
                        onPressed: onSort,
                        child: Center(child: _SortGlyph(sortName)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 排序图标先缩至一半，换图后再恢复，不叠加绘制两枚图标。
class _SortGlyph extends StatelessWidget {
  const _SortGlyph(this.sortName);
  final bool sortName;

  @override
  Widget build(BuildContext context) {
    final color = TgTheme.of(context).bar.icon;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: sortName ? 1.0 : 0.0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      curve: Curves.easeInOutSine,
      builder: (_, factor, _) => Transform.scale(
        scale: .5 + (factor - .5).abs(),
        child: TgIcon(
          factor >= .5 ? 'msg_contacts_time' : 'msg_contacts_name',
          color: color,
        ),
      ),
    );
  }
}

/// 竖屏会话主界面在线时显示 Yunhugram 标题，断线时显示连接状态。
/// 竖屏聊天页顶栏标题：正常显示 Yunhugram，遇到短暂重连时静默宽限 3.5 秒，仅持续断网才显示连接状态。
class _ChatListTitle extends StatefulWidget {
  const _ChatListTitle({
    required this.title,
    this.connectionLabel,
    this.onRetryConnection,
  });
  final String title;
  final String? connectionLabel;
  final VoidCallback? onRetryConnection;

  @override
  State<_ChatListTitle> createState() => _ChatListTitleState();
}

class _ChatListTitleState extends State<_ChatListTitle> {
  static const _grace = Duration(milliseconds: 3500);
  Timer? _timer;
  bool _showStatus = false;

  @override
  void initState() {
    super.initState();
    _sync(widget.connectionLabel);
  }

  @override
  void didUpdateWidget(_ChatListTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connectionLabel != widget.connectionLabel) {
      _sync(widget.connectionLabel);
    }
  }

  void _sync(String? label) {
    if (label == null) {
      _timer?.cancel();
      _timer = null;
      if (_showStatus) setState(() => _showStatus = false);
      return;
    }
    if (_showStatus) return;
    _timer ??= Timer(_grace, () {
      _timer = null;
      if (mounted && widget.connectionLabel != null) {
        setState(() => _showStatus = true);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final status = _showStatus ? widget.connectionLabel : null;
    if (status != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onRetryConnection,
        child: TgBarTitle(status),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        header: true,
        label: widget.title,
        child: Text(
          'Yunhugram',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Tg.text(
            21,
            color: palette.brightness == Brightness.dark
                ? palette.bar.title
                : const Color(0xff168bdb),
            weight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
