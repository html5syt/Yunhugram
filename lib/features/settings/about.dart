import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme/theme.dart';
import 'card.dart';
import 'row.dart';

/// 替代 Telegram 帮助区的「关于云湖」分组，沿用原版图标配色与圆角分组样式。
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
      // 系统无法调起外部浏览器时统一弹出下方提示。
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
        SettingsSectionCard(
          header: s('aboutYunhu'),
          children: [
            SettingsRow(
              title: s('aboutAgreement'),
              icon: 'faq',
              colors: const (0xff1ca5ed, 0xff1387e1),
              onTap: () => _open(_agreement),
            ),
            SettingsRow(
              title: s('aboutPrivacy'),
              icon: 'policy',
              colors: const (0xff55ca47, 0xff27b434),
              onTap: () => _open(_privacy),
            ),
            // 原客户端的模型备案公示链接核实后在此补充。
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
        FutureBuilder<PackageInfo>(
          future: _package,
          builder: (context, snapshot) {
            final info = snapshot.data;
            return TgButton(
              onPressed: () => _open(_registry),
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
              child: Text(
                [
                  if (info != null) 'Yunhugram ${info.version}',
                  '北京九万智达科技有限公司',
                  '京ICP备20012521号-8A',
                ].join('\n'),
                textAlign: TextAlign.center,
                style: Tg.text(13, color: p.secondaryText).copyWith(height: 1.45),
              ),
            );
          },
        ),
      ],
    );
  }
}
