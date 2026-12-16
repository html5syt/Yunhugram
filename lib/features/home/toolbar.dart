import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import '../../core/connection_status.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/button.dart';
import '../../ui/desktop/desktop_search_field.dart';
import '../../ui/desktop/desktop_toolbar.dart';
import '../../ui/more_button.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/platform.dart';
import '../../ui/controls/search_field.dart';
import '../../ui/theme/theme.dart';
import 'navigation.dart';

part 'header_actions.dart';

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
    required this.onProfileQr,
    required this.searching,
    required this.searchController,
    required this.searchFocus,
    required this.onQuery,
    required this.onBack,
    this.onRetryConnection,
    this.profileIconColor,
    super.key,
  });
  final int tab;
  final Strings strings;
  final ValueListenable<ConnectionStatus?> connection;
  final VoidCallback onSearch, onBack, onSort, onSettings;
  final VoidCallback? onRetryConnection;
  final ValueChanged<BuildContext> onMenu, onProfileQr;
  final bool searching, sortName;
  final Color? profileIconColor;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final ValueChanged<String> onQuery;
  Widget _more({Color? iconColor}) => Builder(
    builder: (anchor) => TgMoreButton(
      key: const ValueKey('more'),
      label: strings('more'),
      iconColor: iconColor,
      onTap: () => onMenu(anchor),
    ),
  );

  Widget _profileQr({required Color color}) => Builder(
    builder: (anchor) => SizedBox(
      width: 48,
      child: TgButton(
        key: const ValueKey('profile_qr'),
        label: strings('profileQr'),
        padding: EdgeInsets.zero,
        highlightColor: TgTheme.of(anchor).bar.selector,
        onPressed: () => onProfileQr(anchor),
        child: Center(
          child: VectorGraphic(
            loader: const AssetBytesLoader(
              'assets/telegram/outline_header_qr_24.vec',
            ),
            width: 24,
            height: 24,
            colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
          ),
        ),
      ),
    ),
  );

  Widget _desktopToolbar(BuildContext context) {
    // 会话保留常驻搜索，连接状态由列表左下的提示显示。
    if (tab == 0 || searching) {
      return TgDesktopToolbar(
        startInset: TgDesktopToolbar.edgeInset,
        actions: const [],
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
      startInset: 24,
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
    final desktop = tgIsDesktopLayout(context);
    if (!desktop && tab == 1 && !searching) {
      return _ContactsHeader(
        title: strings('contacts'),
        search: strings('search'),
        sort: strings(sortName ? 'sortDefault' : 'sortName'),
        sortName: sortName,
        onSearch: onSearch,
        onSort: onSort,
      );
    }
    if (desktop && (tab != 4 || searching)) {
      return _desktopToolbar(context);
    }
    return ColoredBox(
      color: tab == 4 && !searching
          ? const Color(0x00000000)
          : TgTheme.of(context).bar.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!searching)
            TgBar.transparent(
              leading: tab == 4
                  ? SizedBox(
                      height: Tg.barHeight,
                      child: _profileQr(
                        color: profileIconColor ?? TgTheme.of(context).bar.icon,
                      ),
                    )
                  : null,
              leadingInset: tab == 0 ? 18 : 16,
              title: tab == 0
                  ? ValueListenableBuilder<ConnectionStatus?>(
                      valueListenable: connection,
                      builder: (context, value, _) => _ChatListTitle(
                        title: strings('chats'),
                        connectionLabel: value?.state == 'online'
                            ? null
                            : strings(value?.state ?? 'connecting'),
                        onRetryConnection: onRetryConnection,
                      ),
                    )
                  : TgBarTitle(tab == 4 ? '' : strings(homeTabs[tab])),
              actions: [
                if (tab == 4)
                  TgBarButton(
                    'msg_settings',
                    key: const ValueKey('profile_header_settings'),
                    label: strings('settings'),
                    iconColor: profileIconColor,
                    onTap: onSettings,
                  ),
                if (tab == 0 || tab == 4)
                  _more(iconColor: tab == 4 ? profileIconColor : null),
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
