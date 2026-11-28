import 'package:flutter/widgets.dart';
import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/avatar.dart';
import 'bottom_fade.dart';
import 'chats.dart';
import 'controller.dart';
import 'models.dart';
import 'navigation.dart';
import 'search.dart';
import 'toolbar.dart';
import '../contacts/page.dart';
import '../contacts/add_panel.dart';
import '../../ui/dialogs.dart';
import '../contacts/invitations.dart';

/// 把底栏和渐隐叠在当前页上。列表独立加载数据和保存滚动位置。
class HomePanel extends StatelessWidget {
  const HomePanel({
    required this.app,
    required this.home,
    required this.strings,
    required this.tab,
    required this.sortName,
    required this.onSort,
    required this.search,
    required this.searching,
    required this.input,
    required this.focus,
    required this.onTab,
    required this.onSearch,
    required this.onMenu,
    required this.onSettings,
    required this.onBack,
    required this.onOpen,
    required this.onDelete,
    this.selected,
    super.key,
  });
  final AppController app;
  final HomeController home;
  final Strings strings;
  final int tab;
  final bool sortName;
  final HomeSearch search;
  final bool searching;
  final TextEditingController input;
  final FocusNode focus;
  final ValueChanged<int> onTab;
  final VoidCallback onSearch, onSettings, onBack, onSort;
  final ValueChanged<BuildContext> onMenu;
  final ValueChanged<Peer> onOpen;
  final ValueChanged<Conversation> onDelete;
  final String? selected;
  Widget _placeholder(TgPalette palette) => ColoredBox(
    color: palette.groupedSurface,
    child: Center(
      child: Text(
        strings('notReady'),
        style: Tg.text(16, color: palette.sectionText),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final user = app.user!;
    final inset = MediaQuery.paddingOf(context).bottom;
    final bottomPadding = HomeNavigation.clearance + inset;
    return Column(
      children: [
        HomeToolbar(
          tab: tab,
          sortName: sortName,
          onSort: onSort,
          strings: strings,
          connection: home.connection,
          onSearch: onSearch,
          onMenu: onMenu,
          onSettings: onSettings,
          searching: searching,
          searchController: input,
          searchFocus: focus,
          onQuery: search.change,
          onBack: onBack,
        ),
        Expanded(
          child: searching
              ? SafeArea(
                  top: false,
                  child: ValueListenableBuilder<List<Conversation>>(
                    valueListenable: home.conversations,
                    builder: (context, rows, _) => SearchView(
                      search: search,
                      strings: strings,
                      onOpen: onOpen,
                      local: rows,
                    ),
                  ),
                )
              : Stack(
                  children: [
                    Positioned.fill(
                      child: IndexedStack(
                        index: tab,
                        children: [
                          ChatsView(
                            controller: home,
                            strings: strings,
                            onOpen: onOpen,
                            onDelete: onDelete,
                            bottomPadding: bottomPadding,
                            selected: selected,
                          ),
                          ContactsView(
                            home: home,
                            strings: strings,
                            sortName: sortName,
                            bottomPadding: bottomPadding,
                            onOpen: onOpen,
                            onInvite: (target) => inviteFriend(
                              context,
                              app.client!,
                              target,
                              strings,
                            ),
                            selected: selected,
                            onAdd: () async {
                              final added = await showTgPanel<bool>(
                                context,
                                (_) => AddContactPanel(
                                  client: app.client!,
                                  strings: strings,
                                ),
                                label: strings('addContact'),
                              );
                              if (added == true && context.mounted) {
                                await noticeTg(
                                  context,
                                  strings,
                                  strings('added'),
                                );
                                await home.refresh(force: true);
                              }
                            },
                          ),
                          _placeholder(palette),
                          _placeholder(palette),
                          // 资料页设计尚未确定，先保留入口和顶栏操作。
                          _placeholder(palette),
                        ],
                      ),
                    ),
                    HomeBottomFade(position: tab.toDouble(), inset: inset),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: inset + HomeNavigation.margin,
                      child: HomeNavigation(
                        index: tab,
                        onChanged: onTab,
                        strings: strings,
                        profile: TgAvatar(
                          id: user['id'] as String,
                          name: user['name'] as String,
                          url: user['avatarUrl'] as String,
                          size: 22,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
