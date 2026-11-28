import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/detail_row.dart';
import '../../ui/dialogs.dart';
import '../../ui/list_cell.dart';
import '../../ui/load_state.dart';
import '../../ui/section_row.dart';
import '../../ui/theme.dart';
import '../home/bot_panel.dart';
import 'subpage.dart';

/// 机器人控制台显示自己的机器人，复用已有创建入口和自绘列表行。
class OwnedBotsPage extends StatefulWidget {
  const OwnedBotsPage({
    required this.client,
    required this.strings,
    required this.avatar,
    required this.onCreated,
    super.key,
  });
  final CoreClient client;
  final Strings strings;
  final String avatar;
  final VoidCallback onCreated;

  @override
  State<OwnedBotsPage> createState() => _OwnedBotsPageState();
}

class _OwnedBotsPageState extends State<OwnedBotsPage> {
  late Future<Map<String, dynamic>> _bots = widget.client.request(
    'getOwnedBots',
  );
  void _reload() =>
      setState(() => _bots = widget.client.request('getOwnedBots'));

  Future<void> _create() async {
    final created = await showTgPanel<bool>(
      context,
      (_) => BotPanel(
        client: widget.client,
        strings: widget.strings,
        avatar: widget.avatar,
      ),
      label: widget.strings('createBot'),
    );
    if (mounted && created == true) {
      _reload();
      widget.onCreated();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    return ProfileSubpage(
      title: s('botConsole'),
      strings: s,
      body: Column(
        children: [
          TgDetailRow(
            title: s('createBot'),
            accent: true,
            leading: TgIcon('msg_addbot', color: palette.accentText),
            onTap: _create,
          ),
          TgSectionRow(title: s('ownedBots')),
          Expanded(
            child: FutureBuilder(
              future: _bots,
              builder: (context, snapshot) {
                final bots = (snapshot.data?['bots'] as List? ?? const [])
                    .cast<Map<String, dynamic>>();
                final error = snapshot.error;
                return LoadState(
                  strings: s,
                  loading: snapshot.connectionState != ConnectionState.done,
                  error: error is ClientError
                      ? error.message
                      : (error == null ? null : s('failed')),
                  emptyLabel: 'noOwnedBots',
                  isEmpty: bots.isEmpty,
                  onRetry: _reload,
                  palette: palette,
                  child: ColoredBox(
                    color: palette.surface,
                    child: ListView.builder(
                      itemExtent: TgListCell.extent(context, contact: true),
                      itemCount: bots.length,
                      itemBuilder: (context, i) {
                        final bot = bots[i];
                        final id = bot['id'] as String;
                        final intro = bot['introduction'] as String? ?? '';
                        return TgListCell(
                          id: id,
                          title: bot['name'] as String? ?? id,
                          subtitle: intro.isEmpty ? id : intro,
                          avatar: bot['avatarUrl'] as String? ?? '',
                          contact: true,
                          desktopKind: DesktopDialogKind.bot,
                          // TODO(机器人管理)：后续在独立页面加入设置、停用及命令管理。
                          onTap: () => noticeTg(
                            context,
                            s,
                            '${bot['name'] ?? id}\n${s('accountId')} $id${intro.isEmpty ? '' : '\n$intro'}',
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
