import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/bar.dart';
import '../../ui/controls/detail_row.dart';
import '../../ui/dialogs.dart';
import '../../ui/controls/list_cell.dart';
import '../../ui/load_state.dart';
import '../../ui/controls/section_row.dart';
import '../../ui/theme/theme.dart';
import '../home/bot_panel.dart';
import 'subpage.dart';
import '../../ui/toast.dart';

/// 机器人控制台显示自己的机器人，复用已有创建入口和自绘列表行。
class OwnedBotsPage extends StatefulWidget {
  const OwnedBotsPage({
    required this.app,
    required this.strings,
    required this.avatar,
    required this.onChanged,
    super.key,
  });
  final AppController app;
  final Strings strings;
  final String avatar;
  final VoidCallback onChanged;

  @override
  State<OwnedBotsPage> createState() => _OwnedBotsPageState();
}

class _OwnedBotsPageState extends State<OwnedBotsPage> {
  late Future<Map<String, dynamic>> _bots = widget.app.client!.request(
    'getOwnedBots',
  );
  void _reload() {
    setState(() {
      _bots = widget.app.client!.request('getOwnedBots');
    });
  }

  Future<void> _create() async {
    final created = await showTgPanel<bool>(
      context,
      (_) => BotPanel(
        client: widget.app.client!,
        strings: widget.strings,
        avatar: widget.avatar,
      ),
      label: widget.strings('createBot'),
    );
    if (mounted && created == true) {
      _reload();
      widget.onChanged();
    }
  }

  Future<void> _openBot(Map<String, dynamic> bot) async {
    final changed = await openProfilePage<bool>(
      context,
      widget.app,
      (_) => _BotDetails(app: widget.app, strings: widget.strings, bot: bot),
    );
    if (mounted && changed == true) {
      _reload();
      widget.onChanged();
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
                          onTap: () => _openBot(bot),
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

/// 单个机器人的资料页；成功保存后返回控制台重新读取列表。
class _BotDetails extends StatelessWidget {
  const _BotDetails({
    required this.app,
    required this.strings,
    required this.bot,
  });

  final AppController app;
  final Strings strings;
  final Map<String, dynamic> bot;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final id = bot['id'] as String;
    final name = bot['name'] as String? ?? id;
    final intro = bot['introduction'] as String? ?? '';
    final avatar = bot['avatarUrl'] as String? ?? '';
    final private = bot['private'] as bool?;
    return ProfileSubpage(
      title: name,
      strings: s,
      actions: [
        if (private != null)
          TgBarButton(
            'group_edit_profile',
            label: s('editBot'),
            onTap: () async {
              final saved = await showTgPanel<bool>(
                context,
                (_) => BotPanel(
                  client: app.client!,
                  strings: s,
                  avatar: avatar,
                  draft: (
                    id: id,
                    name: name,
                    introduction: intro,
                    private: private,
                  ),
                ),
                label: s('editBot'),
              );
              if (context.mounted && saved == true) {
                Navigator.pop(context, true);
              }
            },
          ),
      ],
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: TgAvatar(id: id, name: name, url: avatar, size: 90),
            ),
          ),
          TgSectionRow(title: s('profileInfo')),
          TgDetailRow(
            title: id,
            subtitle: s('accountId'),
            divider: true,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: id));
              if (context.mounted) showTgToast(context, s('botIdCopied'));
            },
          ),
          if (intro.isNotEmpty)
            TgDetailRow(title: intro, subtitle: s('botIntro'), divider: true),
          if (private != null)
            TgDetailRow(
              title: s(private ? 'botPrivate' : 'botPublic'),
              subtitle: s('botVisibility'),
            ),
        ],
      ),
    );
  }
}
