import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vector_graphics/vector_graphics.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import 'accounts.dart';
import 'page.dart';

/// 桌面设置弹窗中的平铺单行项（统一 22px 图标与悬停底色，复刻 Telegram Desktop 风格）。
class DesktopSettingsRow extends StatefulWidget {
  const DesktopSettingsRow({
    required this.title,
    required this.leading,
    required this.onTap,
    this.value,
    this.destructive = false,
    super.key,
  });

  final String title;
  final Widget leading;
  final String? value;
  final bool destructive;
  final VoidCallback onTap;

  @override
  State<DesktopSettingsRow> createState() => _DesktopSettingsRowState();
}

class _DesktopSettingsRowState extends State<DesktopSettingsRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final titleColor = widget.destructive
        ? palette.errorText
        : palette.primaryText;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: ColoredBox(
        color: _hovered ? palette.desktopMenu.hover : const Color(0x00000000),
        child: TgButton(
          onPressed: widget.onTap,
          radius: 0,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 24,
                child: Center(child: widget.leading),
              ),
              const SizedBox(width: 22),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tgDesktopText(14, titleColor),
                ),
              ),
              if (widget.value != null) ...[
                const SizedBox(width: 12),
                Text(
                  widget.value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tgDesktopText(13, palette.accentText),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 渲染 Telegram 原版 72x72 矢量设置图标为统一 22px 桌面平铺样式。
Widget desktopSettingsVecIcon(String asset, Color color) => VectorGraphic(
  loader: AssetBytesLoader('assets/telegram/$asset'),
  width: 22,
  height: 22,
  colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
);

/// 桌面端「关于云湖」分组：去除移动端彩色圆底徽章，改为与 Telegram Desktop 一致的平铺行列表。
class DesktopSettingsAboutSection extends StatefulWidget {
  const DesktopSettingsAboutSection({required this.strings, super.key});

  final Strings strings;

  @override
  State<DesktopSettingsAboutSection> createState() =>
      _DesktopSettingsAboutSectionState();
}

class _DesktopSettingsAboutSectionState
    extends State<DesktopSettingsAboutSection> {
  static const _agreement = 'https://www.yhchat.com/support/agreement';
  static const _privacy = 'https://www.yhchat.com/support/privacy_policy';
  static const _releases =
      'https://github.com/html5syt/Yunhugram/releases/latest';
  static const _registry = 'https://beian.miit.gov.cn/';
  static const _email = 'support@jwzhd.com';
  late final Future<PackageInfo> _package = PackageInfo.fromPlatform();

  Future<void> _open(String link) async {
    try {
      if (await launchUrl(
        Uri.parse(link),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } on PlatformException {
      // 无法调起外部浏览器时给出提示。
    }
    final s = widget.strings;
    if (mounted) await noticeTg(context, s, s('openChatLinkFailed'));
  }

  Future<void> _copyEmail() async {
    await Clipboard.setData(const ClipboardData(text: _email));
    final s = widget.strings;
    if (mounted) await noticeTg(context, s, s('aboutContactCopied'));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final iconColor = palette.secondaryText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
          child: Text(
            s('aboutYunhu'),
            style: tgDesktopText(13, palette.accentText, semibold: true),
          ),
        ),
        DesktopSettingsRow(
          title: s('aboutAgreement'),
          leading: desktopSettingsVecIcon('settings_faq.vec', iconColor),
          onTap: () => _open(_agreement),
        ),
        DesktopSettingsRow(
          title: s('aboutPrivacy'),
          leading: desktopSettingsVecIcon('settings_policy.vec', iconColor),
          onTap: () => _open(_privacy),
        ),
        DesktopSettingsRow(
          title: s('aboutContact'),
          value: _email,
          leading: desktopSettingsVecIcon('settings_ask.vec', iconColor),
          onTap: _copyEmail,
        ),
        DesktopSettingsRow(
          title: s('aboutUpdates'),
          leading: TgIcon('msg_download', size: 22, color: iconColor),
          onTap: () => _open(_releases),
        ),
        FutureBuilder<PackageInfo>(
          future: _package,
          builder: (context, snapshot) {
            final info = snapshot.data;
            return TgButton(
              onPressed: () => _open(_registry),
              radius: 0,
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
              child: Text(
                [
                  if (info != null) 'Yunhugram ${info.version}',
                  '北京九万智达科技有限公司',
                  '京ICP备20012521号-8A',
                ].join('\n'),
                textAlign: TextAlign.center,
                style: tgDesktopText(
                  12,
                  palette.secondaryText,
                ).copyWith(height: 1.5),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// 桌面设置弹窗内的「我的账号」子页面。
class DesktopSettingsAccountView extends StatelessWidget {
  const DesktopSettingsAccountView({
    required this.app,
    required this.strings,
    required this.onLogout,
    super.key,
  });

  final AppController app;
  final Strings strings;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final user = app.user ?? const <String, dynamic>{};
    final name = (user['name'] as String?) ?? '';
    final id = (user['id'] as String?) ?? '';
    final phone = (user['phone'] as String?) ?? '';
    final avatar = (user['avatarUrl'] as String?) ?? '';
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 16),
          child: Row(
            children: [
              TgAvatar(id: id, name: name, url: avatar, size: 58),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tgDesktopText(
                        16,
                        palette.primaryText,
                        semibold: true,
                      ),
                    ),
                    if (phone.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        phone,
                        style: tgDesktopText(13, palette.secondaryText),
                      ),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      '${strings('cloudId')} $id',
                      style: tgDesktopText(13, palette.secondaryText),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        ColoredBox(
          color: palette.groupedSurface,
          child: const SizedBox(height: 8),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SettingsAccountsCard(app: app, strings: strings),
        ),
        ColoredBox(
          color: palette.groupedSurface,
          child: const SizedBox(height: 8),
        ),
        DesktopSettingsRow(
          title: strings('logout'),
          destructive: true,
          leading: TgIcon('msg_leave', size: 22, color: palette.errorText),
          onTap: () async {
            onLogout();
            await confirmLogout(context, app, strings);
          },
        ),
      ],
    );
  }
}

/// 桌面设置弹窗内的「语言」子页面，采用 Telegram Desktop 单选勾选样式。
class DesktopSettingsLanguageView extends StatelessWidget {
  const DesktopSettingsLanguageView({required this.app, super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final code = app.locale.languageCode;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        _LanguageOption(
          title: '简体中文',
          subtitle: 'Simplified Chinese',
          selected: code == 'zh',
          palette: palette,
          onTap: () {
            if (code != 'zh') app.toggleLanguage();
          },
        ),
        _LanguageOption(
          title: 'English',
          subtitle: 'English',
          selected: code == 'en',
          palette: palette,
          onTap: () {
            if (code != 'en') app.toggleLanguage();
          },
        ),
      ],
    );
  }
}

class _LanguageOption extends StatelessWidget {
  const _LanguageOption({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String title, subtitle;
  final bool selected;
  final TgPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TgButton(
    onPressed: onTap,
    radius: 0,
    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: tgDesktopText(14, palette.primaryText, semibold: true),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: tgDesktopText(12, palette.secondaryText)),
            ],
          ),
        ),
        if (selected)
          TgIcon('ic_ab_done', size: 20, color: palette.accentText),
      ],
    ),
  );
}
