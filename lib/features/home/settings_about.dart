import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'settings_row.dart';

/// 用 Telegram 帮助区的布局显示云湖协议和本客户端的版本。
class SettingsAbout extends StatefulWidget {
  const SettingsAbout({required this.strings, super.key});

  final Strings strings;

  @override
  State<SettingsAbout> createState() => _SettingsAboutState();
}

class _SettingsAboutState extends State<SettingsAbout> {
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
      // 与浏览器无法启动时使用同一条提示。
    }
    final s = widget.strings;
    if (mounted) await noticeTg(context, s, s('openChatLinkFailed'));
  }

  Future<void> _copyContact() async {
    await Clipboard.setData(const ClipboardData(text: _email));
    final s = widget.strings;
    if (mounted) await noticeTg(context, s, s('aboutContactCopied'));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final p = TgTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: p.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 18, 8),
                child: Semantics(
                  header: true,
                  child: Text(
                    s('aboutYunhu'),
                    style: Tg.text(
                      14,
                      color: p.accentText,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              FutureBuilder<PackageInfo>(
                future: _package,
                builder: (context, snapshot) {
                  final info = snapshot.data;
                  return info == null
                      ? const SizedBox.shrink()
                      : SettingsRow(title: s('version'), value: info.version);
                },
              ),
              SettingsRow(
                title: s('aboutAgreement'),
                icon: 'faq',
                colors: const (0xff54b5ed, 0xff298ee2),
                onTap: () => _open(_agreement),
              ),
              SettingsRow(
                title: s('aboutPrivacy'),
                icon: 'policy',
                colors: const (0xff59bf6e, 0xff39a952),
                onTap: () => _open(_privacy),
              ),
              // 待确认模型备案公示地址后再显示入口。
              SettingsRow(
                title: s('aboutContact'),
                value: _email,
                icon: 'ask',
                colors: const (0xfff09f1b, 0xffe18a11),
                onTap: _copyContact,
              ),
              SettingsRow(
                title: s('aboutUpdates'),
                onTap: () => _open(_releases),
              ),
            ],
          ),
        ),
        TgButton(
          onPressed: () => _open(_registry),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Text(
            '北京九万智达科技有限公司\n京ICP备20012521号-8A',
            textAlign: TextAlign.center,
            style: Tg.text(13, color: p.secondaryText).copyWith(height: 1.4),
          ),
        ),
      ],
    );
  }
}
