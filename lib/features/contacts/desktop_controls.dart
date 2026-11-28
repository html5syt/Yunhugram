import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/desktop_icon_button.dart';
import '../../ui/painting/desktop_contact_style.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme.dart';

/// 联系人标题沿用原版弹窗尺寸，排序按钮显示切换后的顺序。
class DesktopContactToolbar extends StatelessWidget {
  const DesktopContactToolbar({
    required this.strings,
    required this.sortName,
    required this.onSort,
    required this.onSearch,
    super.key,
  });

  final Strings strings;
  final bool sortName;
  final VoidCallback onSort, onSearch;

  @override
  Widget build(BuildContext context) {
    final colors = DesktopContactColors.resolve(TgTheme.of(context).brightness);
    Widget icon(String asset, String label, VoidCallback action) => SizedBox(
      width: 48,
      child: TgDesktopIconButton(
        label: label,
        onTap: action,
        icon: AssetImage('assets/telegram/$asset.png'),
        iconBounds: const Rect.fromLTWH(10, 15, 24, 24),
        pressBounds: const Rect.fromLTWH(1, 6, 42, 42),
        color: colors.icon,
        hoverColor: colors.hoverIcon,
        pressColor: colors.press,
      ),
    );
    return ColoredBox(
      color: colors.surface,
      child: SizedBox(
        height: 54,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(width: 24),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  strings('contacts'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tgDesktopText(16, colors.heading, semibold: true),
                ),
              ),
            ),
            icon('info_search', strings('search'), onSearch),
            icon(
              sortName ? 'contacts_online' : 'contacts_alphabet',
              strings(sortName ? 'sortDefault' : 'sortName'),
              onSort,
            ),
          ],
        ),
      ),
    );
  }
}

/// 原版联系人弹窗的添加入口位于列表下方，不覆盖列表内容。
class DesktopContactAdd extends StatelessWidget {
  const DesktopContactAdd({
    required this.label,
    required this.colors,
    required this.onTap,
    super.key,
  });

  final String label;
  final DesktopContactColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 8),
        child: TgButton(
          onPressed: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
          highlightColor: colors.hover,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tgDesktopText(14, colors.action, semibold: true),
          ),
        ),
      ),
    ),
  );
}
