import 'package:flutter/widgets.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/more_button.dart';
import '../../ui/platform.dart';
import '../contacts/desktop_controls.dart';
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
  final ValueNotifier<String> connection;
  final VoidCallback onSearch, onSettings, onBack, onSort;
  final ValueChanged<BuildContext> onMenu;
  final bool searching, sortName;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final ValueChanged<String> onQuery;
  Widget _icon(String asset, String key, String label, VoidCallback pressed) =>
      TgBarButton(asset, key: ValueKey(key), label: label, onTap: pressed);
  @override
  Widget build(BuildContext context) {
    if (!searching && tab == 1 && tgUsesDesktopUi) {
      return DesktopContactToolbar(
        strings: strings,
        sortName: sortName,
        onSort: onSort,
        onSearch: onSearch,
      );
    }
    return ColoredBox(
      color: TgTheme.of(context).bar.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!searching)
            TgBar.transparent(
              title: tab == 0
                  ? ValueListenableBuilder<String>(
                      valueListenable: connection,
                      builder: (context, value, _) => TgBarTitle(
                        strings(value == 'online' ? 'chats' : value),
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
                if (tab == 0 || tab == 1 || tab == 4)
                  Builder(
                    builder: (anchor) => tab == 1
                        ? _icon(
                            'msg_contacts_name',
                            'more',
                            strings('more'),
                            () => onMenu(anchor),
                          )
                        : TgMoreButton(
                            key: const ValueKey('more'),
                            label: strings('more'),
                            onTap: () => onMenu(anchor),
                          ),
                  ),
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
