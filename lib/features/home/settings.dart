import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/bar.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/menu.dart';
import '../../ui/more_button.dart';
import '../../ui/page_route.dart';
import '../../ui/theme.dart';
import '../contacts/invitations.dart';
import '../profile/activity_page.dart';
import '../profile/subpage.dart';
import 'accent_picker.dart';
import 'account_selector.dart';
import 'controller.dart';
import 'folders/settings.dart';

/// 在窄屏打开独立设置页。
Future<void> openSettings(
  BuildContext context,
  AppController app,
  HomeController home,
) async {
  await pushTgPage<void>(
    context,
    (context) => ColoredBox(
      color: TgTheme.of(context).surface,
      child: SafeArea(
        child: SettingsView(
          app: app,
          home: home,
          onBack: () => Navigator.pop(context),
        ),
      ),
    ),
  );
}

/// 设置主列表。宽屏时放在详情栏内。
class SettingsView extends StatelessWidget {
  const SettingsView({
    required this.app,
    required this.home,
    required this.onBack,
    this.inColumn = false,
    super.key,
  });
  final AppController app;
  final HomeController home;
  final VoidCallback onBack;
  final bool inColumn;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final s = Strings(app.locale);
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): onBack},
        child: Focus(
          autofocus: true,
          child: ColoredBox(
            color: TgTheme.of(context).surface,
            child: Column(
              children: [
                TgBar(
                  key: const ValueKey('settings_header'),
                  leading: inColumn
                      ? null
                      : TgBarButton(
                          'ic_ab_back',
                          key: const ValueKey('settings_back'),
                          width: 56,
                          label: s('back'),
                          onTap: onBack,
                        ),
                  title: TgBarTitle(s('settings')),
                  actions: [
                    if (app.activeAccountId != null && app.accounts.isNotEmpty)
                      SettingsAccountSelector(app: app, strings: s),
                    Builder(
                      builder: (anchor) => TgMoreButton(
                        key: const ValueKey('settings_more'),
                        label: s('more'),
                        onTap: () => _menu(anchor, s),
                      ),
                    ),
                    if (inColumn)
                      TgBarButton(
                        'miniplayer_close',
                        key: const ValueKey('settings_back'),
                        label: s('back'),
                        onTap: onBack,
                      ),
                  ],
                ),
                Expanded(
                  child: Builder(builder: (context) => _sections(context, s)),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _sections(BuildContext context, Strings s) {
    final palette = TgTheme.of(context);
    return ColoredBox(
      color: palette.groupedSurface,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 8),
        children: [
          _section(context, [
            _SettingsRow(
              title: s('appearance'),
              subtitle: s(_themeLabel(app.theme)),
              icon: 'chat',
              colors: const (0xfff09f1b, 0xffe18a11),
              onTap: () => openProfilePage<void>(
                context,
                app,
                (_) => _AppearanceView(app: app),
              ),
            ),
            _SettingsRow(
              title: s('chatFolders'),
              icon: 'folders',
              colors: const (0xff54b5ed, 0xff298ee2),
              onTap: () => openProfilePage<void>(
                context,
                app,
                (_) => FolderSettings(app: app, home: home, strings: s),
              ),
            ),
            _SettingsRow(
              title: s('language'),
              value: app.locale.languageCode == 'zh' ? '中文' : 'English',
              icon: 'language',
              colors: const (0xffc46ef4, 0xff9f55df),
              onTap: app.toggleLanguage,
            ),
          ]),
          const SizedBox(height: 10),
          if (app.client != null)
            _section(context, [
              _activity(
                context,
                s,
                ProfileActivity.membership,
                'premium',
                const (0xffb659ff, 0xff617cff),
              ),
              _activity(context, s, ProfileActivity.coinStore, 'stars', const (
                0xffefa612,
                0xffe77512,
              )),
              _SettingsRow(
                title: s('profileInvite'),
                icon: 'invite',
                colors: const (0xff1ca5ed, 0xff1488e1),
                onTap: () => _invite(context, s),
              ),
              _activity(context, s, ProfileActivity.taskCenter, 'gift', const (
                0xfff38b31,
                0xffe26314,
              )),
            ]),
        ],
      ),
    );
  }

  Widget _activity(
    BuildContext context,
    Strings s,
    ProfileActivity activity,
    String icon,
    (int, int) colors,
  ) => _SettingsRow(
    title: s(activity.name),
    icon: icon,
    colors: colors,
    onTap: () => openProfilePage<void>(
      context,
      app,
      (_) => ProfileActivityPage(app: app, strings: s, activity: activity),
    ),
  );

  Future<void> _invite(BuildContext context, Strings s) async {
    final generation = app.generation;
    final target = await showTgPanel<InviteTarget>(
      context,
      (panel) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final target in InviteTarget.values)
            TgTextButton(
              s(target == InviteTarget.wechat ? 'inviteWechat' : 'inviteQQ'),
              onPressed: () => Navigator.pop(panel, target),
            ),
        ],
      ),
      label: s('profileInvite'),
    );
    final client = app.client;
    if (context.mounted &&
        client != null &&
        target != null &&
        app.phase == AppPhase.home &&
        app.generation == generation) {
      await inviteFriend(context, client, target, s);
    }
  }

  Future<void> _menu(BuildContext anchor, Strings s) async {
    final action = await showTgMenu(anchor, [
      TgMenuItem('logout', s('logout'), 'msg_leave', desktopIcon: 'leave'),
    ], label: s('more'));
    if (action == 'logout' && anchor.mounted) {
      await confirmLogout(anchor, app, s);
    }
  }
}

/// 从任一入口退出登录时，都先确认并在失败时显示原因。
Future<void> confirmLogout(
  BuildContext context,
  AppController app,
  Strings s,
) async {
  if (!await confirmTg(
        context,
        s,
        s('logoutConfirm'),
        s('logoutDetail'),
        action: 'logout',
      ) ||
      !context.mounted) {
    return;
  }
  try {
    await app.logout();
  } on ClientError catch (error) {
    if (context.mounted) await noticeTg(context, s, error.message);
  }
}

String _themeLabel(AppTheme theme) => switch (theme) {
  AppTheme.system => 'appearanceSystem',
  AppTheme.day => 'appearanceDay',
  AppTheme.night => 'appearanceNight',
};

Widget _section(BuildContext context, List<Widget> children) => ColoredBox(
  color: TgTheme.of(context).surface,
  child: Column(children: children),
);

class _AppearanceView extends StatefulWidget {
  const _AppearanceView({required this.app});
  final AppController app;

  @override
  State<_AppearanceView> createState() => _AppearanceViewState();
}

class _AppearanceViewState extends State<_AppearanceView> {
  bool _saving = false;

  Future<void> _save(Future<void> Function() change, Strings s) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await change();
    } on ClientError catch (error) {
      if (mounted) await noticeTg(context, s, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings(widget.app.locale);
    return ProfileSubpage(
      title: s('appearance'),
      strings: s,
      body: ListView(
        padding: const EdgeInsets.only(top: 8),
        children: [
          _section(context, [
            for (final theme in AppTheme.values)
              Semantics(
                selected: theme == widget.app.theme,
                child: _SettingsRow(
                  title: s(_themeLabel(theme)),
                  value: theme == widget.app.theme ? '✓' : null,
                  onTap: _saving
                      ? null
                      : () => _save(() => widget.app.setTheme(theme), s),
                ),
              ),
          ]),
          const SizedBox(height: 10),
          AccentPicker(
            selected: widget.app.accent,
            strings: s,
            onChanged: _saving
                ? null
                : (accent) => _save(() => widget.app.setAccent(accent), s),
          ),
        ],
      ),
    );
  }
}

/// 对应 Telegram 设置行的尺寸；图标底板由画布绘制。
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.title,
    this.icon,
    this.colors,
    this.subtitle,
    this.value,
    this.onTap,
  });
  final String title;
  final String? icon, subtitle, value;
  final (int, int)? colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: subtitle == null ? 50 : 60),
      child: TgButton(
        onPressed: onTap,
        padding: const EdgeInsetsDirectional.fromSTEB(
          18,
          4,
          20,
          4,
        ).resolve(Directionality.of(context)),
        child: Row(
          children: [
            if (icon case final icon?) ...[
              SizedBox.square(
                dimension: 28,
                child: CustomPaint(
                  painter: _IconBackground(
                    colors!,
                    p.brightness == Brightness.dark,
                  ),
                  child: Center(
                    child: VectorGraphic(
                      loader: AssetBytesLoader(
                        'assets/telegram/settings_$icon.vec',
                      ),
                      width: 24,
                      height: 24,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 18),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(16, color: p.primaryText),
                  ),
                  if (subtitle case final subtitle?) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tg.text(13, color: p.secondaryText),
                    ),
                  ],
                ],
              ),
            ),
            if (value case final value?) ...[
              const SizedBox(width: 20),
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tg.text(16, color: p.accentText),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IconBackground extends CustomPainter {
  const _IconBackground(this.colors, this.dark);
  final (int, int) colors;
  final bool dark;
  static const _edge = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x4dffffff), Color(0x00ffffff), Color(0x1affffff)],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final background = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    final fill = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(colors.$1), Color(colors.$2)],
    );
    canvas.drawRRect(background, Paint()..shader = fill.createShader(rect));
    if (dark) {
      canvas.drawRRect(
        background.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = _edge.createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_IconBackground old) =>
      colors != old.colors || dark != old.dark;
}
