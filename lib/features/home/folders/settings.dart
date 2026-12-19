import 'package:flutter/widgets.dart';

import '../../../app/controller.dart';
import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import '../controller.dart';
import 'editor.dart';
import 'rows.dart';
import 'store.dart';
import '../../../ui/toast.dart';

/// 本地聊天文件夹管理页，支持新建、编辑、排序与删除。
class FolderSettings extends StatelessWidget {
  const FolderSettings({
    required this.app,
    required this.home,
    required this.strings,
    this.embedded = false,
    super.key,
  });
  final AppController app;
  final HomeController home;
  final Strings strings;
  final bool embedded;

  Future<void> _save(BuildContext context, List<ChatFolder> value) async {
    try {
      await home.folders.replace(value);
    } catch (_) {
      if (context.mounted) {
        showTgToast(context, strings('folderSaveFailed'), error: true);
      }
    }
  }

  Future<void> _edit(BuildContext context, [ChatFolder? folder]) async {
    final edited = await openProfilePage<ChatFolder>(
      context,
      app,
      (_) =>
          FolderEditor(app: app, home: home, strings: strings, folder: folder),
    );
    if (edited == null || !context.mounted) return;
    final folders = home.folders.folders;
    final next = [
      for (final f in folders)
        if (f.id == folder?.id) edited else f,
      if (folder == null) edited,
    ];
    await _save(context, next);
  }

  Future<void> _menu(BuildContext context, ChatFolder folder) async {
    final s = strings;
    final action = await showTgMenu(context, [
      TgMenuItem('edit', s('folderEdit'), 'msg_edit'),
      TgMenuItem('delete', s('delete'), 'msg_delete'),
    ], label: s('more'));
    if (!context.mounted) return;
    if (action == 'edit') {
      await _edit(context, folder);
      return;
    }
    if (action != 'delete' ||
        !await confirmTg(
          context,
          s,
          s('folderDelete'),
          s('folderDeleteInfo'),
          action: 'delete',
        ) ||
        !context.mounted) {
      return;
    }
    await _save(
      context,
      home.folders.folders.where((f) => f.id != folder.id).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final store = home.folders;
    final body = ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final folders = store.folders;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: FolderIntro('filters', s('folderInfo')),
              ),
              SliverToBoxAdapter(child: FolderCaption(s('chatFolders'))),
              SliverReorderableList(
                itemCount: folders.length,
                onReorderItem: (from, to) {
                  if (store.busy || from == to) return;
                  final next = folders.toList();
                  next.insert(to, next.removeAt(from));
                  _save(context, next);
                },
                itemBuilder: (context, i) {
                  final folder = folders[i];
                  final p = TgTheme.of(context);
                  return FolderOption(
                    folder.title,
                    key: ValueKey(folder.id),
                    subtitle: [
                      for (final type in folder.types)
                        folderPeerType(s, type.peerType),
                      if (folder.included.isNotEmpty)
                        s(
                          'folderSelectedChats',
                        ).replaceFirst('{count}', '${folder.included.length}'),
                    ].join(s.locale.languageCode == 'en' ? ', ' : '、'),
                    leading: ReorderableDragStartListener(
                      index: i,
                      enabled: !store.busy,
                      child: Semantics(
                        label: s('folderReorder'),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: TgIcon(
                              'list_reorder',
                              color: p.secondaryText,
                            ),
                          ),
                        ),
                      ),
                    ),
                    onTap: store.busy ? null : () => _edit(context, folder),
                    trailing: Builder(
                      builder: (anchor) => TgBarButton(
                        'msg_actions',
                        label: s('more'),
                        width: 40,
                        height: 40,
                        iconColor: p.secondaryText,
                        onTap: () {
                          if (!store.busy) _menu(anchor, folder);
                        },
                      ),
                    ),
                  );
                },
              ),
              SliverToBoxAdapter(
                child: store.loaded
                    ? FolderOption(
                        s('folderCreate'),
                        accent: true,
                        leading: const FolderAddGlyph(),
                        onTap: store.busy || folders.length >= ChatFolder.limit
                            ? null
                            : () => _edit(context),
                      )
                    : FolderOption(
                        s(store.busy ? 'loading' : 'folderLoadFailed'),
                        accent: true,
                        onTap: store.busy ? null : store.load,
                      ),
              ),
              SliverToBoxAdapter(
                child: FolderCaption(s('folderLocalInfo'), header: false),
              ),
            ],
          );
        },
      );
    if (embedded) return body;
    return ProfileSubpage(
      title: s('chatFolders'),
      strings: s,
      body: body,
    );
  }
}
