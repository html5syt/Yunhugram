import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/glass/glass_sampling.dart';
import '../../../ui/platform.dart';
import '../chats.dart';
import '../controller.dart';
import '../mobile_tabs.dart';
import '../models.dart';
import 'store.dart';
import 'tabs.dart';

/// 首页只在摘要或文件夹快照变化后更新筛选结果。
class FolderChatsView extends StatefulWidget {
  const FolderChatsView({
    required this.home,
    required this.strings,
    required this.onOpen,
    required this.onDelete,
    required this.bottomPadding,
    this.onMenu,
    this.selected,
    super.key,
  });
  final HomeController home;
  final Strings strings;
  final ValueChanged<Peer> onOpen;
  final ValueChanged<Conversation> onDelete;
  final void Function(
    BuildContext anchor,
    Conversation conversation,
    Offset? position,
  )?
  onMenu;
  final double bottomPadding;
  final String? selected;

  @override
  State<FolderChatsView> createState() => _FolderChatsViewState();
}

class _FolderChatsViewState extends State<FolderChatsView> {
  final _storage = PageStorageBucket();
  List<ChatFolder>? _folders;
  List<Conversation>? _source;
  List<FolderRows> _slices = const [];
  String _active = '';

  @override
  Widget build(BuildContext context) {
    final home = widget.home;
    return AnimatedBuilder(
      animation: Listenable.merge([home.folders, home.conversations]),
      builder: (context, _) {
        final folders = home.folders.folders;
        final source = home.conversations.value;
        if (!identical(source, _source) || !identical(folders, _folders)) {
          _source = source;
          _folders = folders;
          _slices = [
            FolderRows(source),
            for (final f in folders) FolderRows(source, f),
          ];
        }
        final ids = ['', for (final f in folders) f.id];
        final desktop = tgIsDesktopLayout(context);
        if (desktop) {
          final activeId = home.folders.selected ?? '';
          final idx = ids.indexOf(activeId);
          final safeIdx = idx < 0 ? 0 : idx;
          return PageStorage(
            bucket: _storage,
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: ChatsView(
                key: ValueKey('desktop_folder_${ids[safeIdx]}'),
                controller: home,
                strings: widget.strings,
                folderId: ids[safeIdx],
                slice: _slices[safeIdx],
                onOpen: widget.onOpen,
                onDelete: widget.onDelete,
                onMenu: widget.onMenu,
                selected: widget.selected,
                bottomPadding: widget.bottomPadding,
                topPadding: 0,
              ),
            ),
          );
        }
        if (!ids.contains(_active)) _active = '';
        final pages = [
          for (var i = 0; i < ids.length; i++)
            ChatsView(
              controller: home,
              strings: widget.strings,
              folderId: ids[i],
              slice: _slices[i],
              onOpen: widget.onOpen,
              onDelete: widget.onDelete,
              onMenu: widget.onMenu,
              selected: widget.selected,
              bottomPadding: widget.bottomPadding,
              topPadding: folders.isEmpty ? 0 : FolderTabs.height,
            ),
        ];
        return PageStorage(
          bucket: _storage,
          child: folders.isEmpty
              ? pages.first
              : HomeMobileTabs(
                  key: ValueKey(ids.join('/')),
                  index: ids.indexOf(_active),
                  layoutInactive: false,
                  onChanged: (index) => setState(() => _active = ids[index]),
                  pages: [
                    for (final page in pages)
                      desktop ? page : HomeTabDragRegion(child: page),
                  ],
                  layer: (viewport, motion, onTap) => TgGlassScene(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: TgGlassBoxSource(child: viewport),
                        ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: FolderTabs(
                            names: [
                              widget.strings('allChats'),
                              for (final f in folders) f.title,
                            ],
                            index: ids.indexOf(_active),
                            rows: _slices,
                            motion: motion,
                            onTap: onTap,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}
