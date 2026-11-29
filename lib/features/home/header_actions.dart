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

/// 会话页在线时显示原版字标，断线时显示连接状态。
class _ChatListTitle extends StatelessWidget {
  const _ChatListTitle({required this.title, this.connectionLabel});
  final String title;
  final String? connectionLabel;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final status = connectionLabel;
    if (status != null) return TgBarTitle(status);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        header: true,
        label: title,
        child: Transform.translate(
          offset: const Offset(0, 2),
          child: VectorGraphic(
            loader: const AssetBytesLoader(
              'assets/telegram/telegram_logo_2.vec',
            ),
            width: 90,
            height: 20.408922,
            colorFilter: ColorFilter.mode(
              palette.brightness == Brightness.dark
                  ? palette.bar.title
                  : const Color(0xff168bdb),
              BlendMode.srcIn,
            ),
          ),
        ),
      ),
    );
  }
}
