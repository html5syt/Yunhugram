import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import '../../core/connection_status.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/desktop_search_field.dart';
import '../../ui/desktop_toolbar.dart';
import '../../ui/more_button.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/platform.dart';
import '../../ui/search_field.dart';
import '../../ui/theme.dart';
import 'navigation.dart';

/// 显示各入口的顶部操作；搜索时改为输入栏。
class HomeToolbar extends StatelessWidget {
  const HomeToolbar({
    required this.tab,
    required this.strings,
    required this.connection,
    required this.sortName,
    required this.onSort,
    required this.onSearch,
    required this.onMenu,
    required this.onSettings,
    required this.searching,
    required this.searchController,
    required this.searchFocus,
    required this.onQuery,
    required this.onBack,
    super.key,
  });
  final int tab;
  final Strings strings;
  final ValueListenable<ConnectionStatus?> connection;
  final VoidCallback onSearch, onSettings, onBack, onSort;
  final ValueChanged<BuildContext> onMenu;
  final bool searching, sortName;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final ValueChanged<String> onQuery;
  Widget _icon(String asset, String key, String label, VoidCallback pressed) =>
      TgBarButton(asset, key: ValueKey(key), label: label, onTap: pressed);
  Widget _more() => Builder(
    builder: (anchor) => TgMoreButton(
      key: const ValueKey('more'),
      label: strings('more'),
      onTap: () => onMenu(anchor),
    ),
  );

  Widget _desktopToolbar(BuildContext context) {
    // 会话保留常驻搜索，连接状态由列表左下的提示显示。
    if (tab == 0 || searching) {
      return TgDesktopToolbar(
        startInset: TgDesktopToolbar.edgeInset,
        actions: [if (tab == 0) _more()],
        child: Padding(
          padding: const EdgeInsets.only(top: 9, bottom: 10),
          child: TgDesktopSearchField(
            key: const ValueKey('dialog_search'),
            label: strings('search'),
            closeLabel: strings('cancel'),
            active: searching,
            controller: searchController,
            focusNode: searchFocus,
            onOpen: onSearch,
            onClose: onBack,
            onChanged: onQuery,
          ),
        ),
      );
    }
    final colors = TgTheme.of(context).desktopHeader;
    return TgDesktopToolbar(
      actions: [
        if (tab == 1) ...[
          TgDesktopToolbarButton(
            icon: const AssetImage('assets/telegram/info_search.png'),
            label: strings('search'),
            onTap: onSearch,
          ),
          TgDesktopToolbarButton(
            icon: AssetImage(
              'assets/telegram/${sortName ? 'contacts_online' : 'contacts_alphabet'}.png',
            ),
            label: strings(sortName ? 'sortDefault' : 'sortName'),
            onTap: onSort,
          ),
        ],
        if (tab == 4) ...[
          TgDesktopToolbarButton(
            icon: const AssetImage('assets/telegram/msg_settings.webp'),
            label: strings('settings'),
            onTap: onSettings,
          ),
          _more(),
        ],
      ],
      child: Text(
        strings(homeTabs[tab]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: tgDesktopText(16, colors.title, semibold: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (tgUsesDesktopUi) return _desktopToolbar(context);
    return ColoredBox(
      color: TgTheme.of(context).bar.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!searching)
            TgBar.transparent(
              title: tab == 0
                  ? ValueListenableBuilder<ConnectionStatus?>(
                      valueListenable: connection,
                      builder: (context, value, _) => TgBarTitle(
                        strings(
                          value?.state == 'online'
                              ? 'chats'
                              : value?.state ?? 'connecting',
                        ),
                      ),
                    )
                  : TgBarTitle(strings(homeTabs[tab])),
              actions: [
                if (tab == 1)
                  _icon('msg_search', 'search', strings('search'), onSearch),
                if (tab == 4)
                  _icon(
                    'msg_settings',
                    'settings',
                    strings('settings'),
                    onSettings,
                  ),
                if (tab == 1)
                  Builder(
                    builder: (anchor) => _icon(
                      'msg_contacts_name',
                      'more',
                      strings('more'),
                      () => onMenu(anchor),
                    ),
                  ),
                if (tab == 0 || tab == 4) _more(),
              ],
            ),
          if (tab == 0 || searching)
            TgSearchField(
              key: const ValueKey('dialog_search'),
              label: strings('search'),
              closeLabel: strings('cancel'),
              active: searching,
              controller: searchController,
              focusNode: searchFocus,
              onOpen: onSearch,
              onClose: onBack,
              onChanged: onQuery,
            ),
        ],
      ),
    );
  }
}
