import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import '../../app/controller.dart';
import '../../core/client.dart';
import '../../core/connection_status.dart';
import '../../l10n/strings.dart';
import '../../ui/glass/glass_sampling.dart';
import '../../ui/desktop/desktop_connection_badge.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import '../../ui/avatar.dart';
import 'bottom_fade.dart';
import 'controller.dart';
import 'desktop_drawer.dart';
import 'desktop_sidebar.dart';
import '../settings/desktop_modal.dart';
import 'bot_panel.dart';
import 'group_panel.dart';
import 'folders/view.dart';
import 'mobile_tabs.dart';
import 'models.dart';
import 'navigation.dart';
import 'search.dart';
import 'search_motion.dart';
import 'toolbar.dart';
import '../contacts/page.dart';
import '../contacts/add_panel.dart';
import '../contacts/desktop_contacts_modal.dart';
import '../../ui/dialogs.dart';
import '../contacts/invitations.dart';
import '../profile/desktop_profile_modal.dart';
import '../profile/page.dart';
import '../profile/qr_page.dart';
import '../../ui/toast.dart';

/// 把底栏和渐隐叠在当前页上。列表分别加载数据并保存滚动位置。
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
    this.onConversationMenu,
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
  final void Function(
    BuildContext anchor,
    Conversation conversation,
    Offset? position,
  )?
  onConversationMenu;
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
    final pages = _pages(context, palette, bottomPadding);
    final searchView = SafeArea(
      top: false,
      child: ValueListenableBuilder<List<Conversation>>(
        valueListenable: home.conversations,
        builder: (context, rows, _) => SearchView(
          search: search,
          strings: strings,
          onOpen: onOpen,
          local: rows,
          selected: selected,
        ),
      ),
    );
    final desktop = tgIsDesktopLayout(context);
    if (desktop) {
      final desktopTab = (tab == 1 || tab == 4) ? 0 : tab;
      final desktopPages = _pages(context, palette, 0);
      return Row(
        key: const ValueKey('home_panel_desktop'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DesktopSidebar(
            home: home,
            strings: strings,
            activeTab: desktopTab,
            onMenuTap: () => showDesktopMainDrawer(
              context: context,
              app: app,
              strings: strings,
              activeTab: desktopTab,
              onSelectTab: (nextTab) {
                if (nextTab == 4) {
                  showDesktopProfileModal(
                    context,
                    app,
                    home,
                    strings,
                    onSettings: onSettings,
                    onAddContact: () => _addContact(context),
                  );
                  return;
                }
                if (nextTab == 1) {
                  showDesktopContactsModal(
                    context: context,
                    home: home,
                    strings: strings,
                    initialSortName: sortName,
                    onSortChanged: (_) => onSort(),
                    onOpen: onOpen,
                    onAddContact: () => _addContact(context),
                  );
                  return;
                }
                onTab(nextTab);
              },
              onOpenSettings: onSettings,
              onOpenQr: () => openProfileQr(
                context,
                app,
                strings,
                user,
                () => home.refresh(force: true),
              ),
              onCreateGroup: () async {
                final groupId = await showTgPanel<String>(
                  context,
                  (_) => CreateGroupPanel(
                    client: app.client!,
                    strings: strings,
                  ),
                  label: strings('createGroup'),
                );
                if (groupId != null) await home.refresh(force: true);
              },
              onAddGroup: () => _addContact(context, initialType: 2),
              onCreateBot: () async {
                final created = await showTgPanel<bool>(
                  context,
                  (_) => BotPanel(
                    client: app.client!,
                    strings: strings,
                    avatar: user['avatarUrl'] as String,
                  ),
                  label: strings('createBot'),
                );
                if (created == true) await home.refresh(force: true);
              },
            ),
            onSelectAllChats: () {
              home.folders.select(null);
              if (tab != 0 || searching) onTab(0);
            },
            onSelectFolder: (id) {
              home.folders.select(id);
              if (tab != 0 || searching) onTab(0);
            },
            onEditFolders: () => showDesktopSettingsModal(
              context,
              app,
              home,
              initialSection: DesktopSettingsSection.folders,
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (_, event) =>
                      searching &&
                          focus.hasFocus &&
                          !(input.value.isComposingRangeValid &&
                              !input.value.composing.isCollapsed)
                      ? search.handleDesktopKey(event)
                      : KeyEventResult.ignored,
                  child: _toolbar(desktopTab, searching),
                ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _searchOverlay(
                        IndexedStack(index: desktopTab, children: desktopPages),
                        searchView,
                      ),
                      _desktopConnectionBadge(context, desktopTab),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return HomeSearchMotion(
      key: const ValueKey('home_panel_mobile'),
      active: searching,
      contacts: tab == 1,
      browse: HomeMobileTabs(
        index: tab,
        onChanged: onTab,
        pages: [
          for (var i = 0; i < pages.length; i++)
            if (i == 4)
              HomeTabDragRegion(child: pages[i])
            else
              Column(
                children: [
                  HomeTabDragRegion(child: _toolbar(i, false)),
                  // 会话行保留自己的横滑手势。
                  Expanded(
                    child: i != 0
                        ? HomeTabDragRegion(child: pages[i])
                        : pages[i],
                  ),
                ],
              ),
        ],
        layer: (viewport, motion, onTap) =>
            _browse(viewport, user, inset, onTap, motion),
      ),
      results: ColoredBox(
        color: palette.surface,
        child: Column(
          children: [
            _toolbar(tab, true),
            Expanded(child: searchView),
          ],
        ),
      ),
    );
  }

  HomeToolbar _toolbar(
    int index,
    bool activeSearch, {
    Color? profileIconColor,
  }) => HomeToolbar(
    tab: index,
    profileIconColor: profileIconColor,
    sortName: sortName,
    onSort: onSort,
    strings: strings,
    connection: home.connection,
    onSearch: onSearch,
    onMenu: onMenu,
    onSettings: onSettings,
    onProfileQr: (anchor) => openProfileQr(
      anchor,
      app,
      strings,
      app.user!,
      () => home.refresh(force: true),
    ),
    searching: activeSearch,
    searchController: input,
    searchFocus: focus,
    onQuery: search.change,
    onBack: onBack,
    onRetryConnection: () {
      home.retryConnection().catchError((_) {});
      home.refresh(force: true);
    },
  );

  /// 搜索期间隐藏但不销毁列表，保留折叠状态和当前滚动位置。
  Widget _searchOverlay(Widget pages, Widget results) => Stack(
    fit: StackFit.expand,
    children: [
      // 页面需要继续布局，但不接收手势、键盘焦点或语义操作。
      Offstage(
        offstage: searching,
        child: TickerMode(
          enabled: !searching,
          child: ExcludeFocus(excluding: searching, child: pages),
        ),
      ),
      if (searching) results,
    ],
  );

  List<Widget> _pages(
    BuildContext context,
    TgPalette palette,
    double bottomPadding,
  ) => [
    FolderChatsView(
      home: home,
      strings: strings,
      onOpen: onOpen,
      onDelete: onDelete,
      onMenu: onConversationMenu,
      bottomPadding: bottomPadding,
      selected: selected,
    ),
    ContactsView(
      home: home,
      strings: strings,
      sortName: sortName,
      bottomPadding: bottomPadding,
      onOpen: onOpen,
      onInvite: (target) => inviteFriend(context, app.client!, target, strings),
      selected: selected,
      onAdd: () => _addContact(context),
    ),
    _placeholder(palette),
    _placeholder(palette),
    ProfileView(
      key: ValueKey(app.generation),
      app: app,
      strings: strings,
      active: tab == 4 && !searching,
      bottomPadding: bottomPadding,
      toolbarBuilder: (_, color) => _toolbar(4, false, profileIconColor: color),
      onSettings: onSettings,
      onAddContact: () => _addContact(context),
      onContactsChanged: () => home.refresh(force: true),
    ),
  ];

  /// 联系人与资料页共用添加好友/群聊的弹层和列表刷新。
  Future<void> _addContact(BuildContext context, {int initialType = 1}) async {
    final added = await showTgPanel<bool>(
      context,
      (_) => AddContactPanel(
        client: app.client!,
        strings: strings,
        initialType: initialType,
      ),
      label: strings(initialType == 2 ? 'addGroup' : 'addContact'),
    );
    if (added == true && context.mounted) {
      showTgToast(context, strings('added'));
      await home.refresh(force: true);
    }
  }

  Widget _desktopConnectionBadge(BuildContext context, int activeTab) => activeTab != 0
      ? const SizedBox.shrink()
      : PositionedDirectional(
          start: 0,
          end: 0,
          bottom: 12,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: ValueListenableBuilder<ConnectionStatus?>(
              valueListenable: home.connection,
              builder: (context, status, _) => TgDesktopConnectionBadge(
                active:
                    status?.state == 'connecting' ||
                    status?.state == 'waiting',
                label: strings('connecting'),
                retryAtMs: status?.retryAtMs,
                countdownLabel: strings.reconnectingIn,
                retryLabel: strings('retryNow'),
                onRetry: () async {
                  try {
                    await home.retryConnection();
                    await home.refresh(force: true);
                  } on ClientError catch (error) {
                    if (context.mounted) app.warning.value = error.message;
                  }
                },
              ),
            ),
          ),
        );

  Widget _browse(
    Widget pages,
    Map<String, dynamic> user,
    double inset,
    ValueChanged<int> onTap,
    ValueListenable<HomeTabFrame> motion,
  ) => TgGlassScene(
    child: Stack(
      children: [
        Positioned.fill(child: TgGlassBoxSource(child: pages)),
        HomeBottomFade(position: tab.toDouble(), inset: inset, motion: motion),
        Positioned(
          left: 0,
          right: 0,
          bottom: inset + HomeNavigation.margin,
          child: SafeArea(
            top: false,
            bottom: false,
            child: HomeNavigation(
            index: tab,
            motion: motion,
            onChanged: onTap,
            strings: strings,
            profile: TgAvatar(
              id: user['id'] as String,
              name: user['name'] as String,
              url: user['avatarUrl'] as String,
              size: 22,
            ),
            ),
          ),
        ),
      ],
    ),
  );
}
