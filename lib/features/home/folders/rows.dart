import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';
import '../models.dart';
import '../../../ui/avatar.dart';

/// 文件夹设置与规则选择器共用 Telegram 的插画、分组和行尺寸。
class FolderIntro extends StatelessWidget {
  const FolderIntro(this.asset, this.text, {this.size = 90, super.key});
  final String asset, text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return ColoredBox(
      color: p.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 18),
        child: Column(
          children: [
            Lottie.asset(
              'assets/telegram/$asset.json',
              width: size,
              height: size,
              repeat: false,
              animate: !MediaQuery.disableAnimationsOf(context),
            ),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: Tg.text(14, color: p.primaryText),
            ),
          ],
        ),
      ),
    );
  }
}

class FolderCaption extends StatelessWidget {
  const FolderCaption(this.text, {this.header = true, super.key});
  final String text;
  final bool header;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
    child: Text(
      text,
      style: Tg.text(
        header ? 15 : 13,
        color: header
            ? TgTheme.of(context).accentText
            : TgTheme.of(context).secondaryText,
        weight: header ? FontWeight.w500 : FontWeight.normal,
      ),
    ),
  );
}

class FolderOption extends StatelessWidget {
  const FolderOption(
    this.title, {
    this.onTap,
    this.icon,
    this.leading,
    this.subtitle,
    this.peer,
    this.checked,
    this.accent = false,
    this.destructive = false,
    this.trailing,
    super.key,
  });
  final String title;
  final VoidCallback? onTap;
  final String? icon, subtitle;
  final Widget? leading;
  final Peer? peer;
  final bool? checked;
  final bool accent, destructive;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final color = destructive
        ? p.errorText
        : accent
        ? p.accentText
        : p.primaryText;
    return ColoredBox(
      color: p.surface,
      child: Semantics(
        checked: checked,
        child: TgButton(
          onPressed: onTap,
          padding: leading == null
              ? const EdgeInsets.symmetric(horizontal: 20)
              : const EdgeInsets.symmetric(horizontal: 7),
          child: SizedBox(
            height: 50,
            child: Row(
              children: [
                if (leading case final control?)
                  control
                else if (peer case final peer?)
                  TgAvatar(
                    id: peer.id,
                    name: peer.title,
                    url: peer.avatar,
                    size: 32,
                  )
                else if (icon case final icon?)
                  TgIcon(icon, color: accent ? color : p.secondaryText),
                if (leading != null)
                  const SizedBox(width: 9)
                else if (peer != null || icon != null)
                  const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tg.text(16, color: color),
                      ),
                      if (subtitle case final value?)
                        Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(13, color: p.secondaryText),
                        ),
                    ],
                  ),
                ),
                ?trailing,
                if (checked == true) TgIcon('ic_ab_done', color: p.accentText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String folderPeerType(Strings s, int type) => s(switch (type) {
  1 => 'contacts',
  2 => 'groups',
  _ => 'bots',
});

/// 原版新建行的加号和圆底分别着色。
class FolderAddGlyph extends StatelessWidget {
  const FolderAddGlyph({super.key});

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return SizedBox(
      width: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          TgIcon('poll_add_circle', color: p.accentText),
          TgIcon('poll_add_plus', color: p.surface),
        ],
      ),
    );
  }
}
