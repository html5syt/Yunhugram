import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import '../painting/desktop_dialog_style.dart';
import '../painting/peer_cell_box.dart';
import '../platform.dart';
import '../theme/theme.dart';

export '../painting/desktop_dialog_style.dart' show DesktopDialogKind;

/// 对话、联系人和搜索结果共用同一种行。头像与文字直接绘制，不创建子控件。
class TgListCell extends LeafRenderObjectWidget {
  const TgListCell({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.draftPrefix = '',
    this.avatar = '',
    this.time = '',
    this.unread = 0,
    this.selected = false,
    this.keyboardSelection,
    this.muted = false,
    this.mentioned = false,
    this.pinned = false,
    this.contact = false,
    this.desktopKind = DesktopDialogKind.person,
    this.onLongPress,
    this.onContextMenu,
    super.key,
  });

  final String id, title, subtitle, draftPrefix, avatar, time;
  final int unread;
  final bool selected, muted, mentioned, pinned, contact;
  final ValueListenable<String?>? keyboardSelection;
  final DesktopDialogKind desktopKind;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final void Function(BuildContext anchor, Offset? position)? onContextMenu;

  static double extent(BuildContext context, {bool contact = false}) =>
      _style(context, contact).extent(MediaQuery.textScalerOf(context));

  static PeerCellStyle _style(BuildContext context, bool contact) {
    final desktop = tgIsDesktopLayout(context);
    return contact
        ? (desktop ? PeerCellStyle.desktopPeer : PeerCellStyle.contact)
        : (desktop ? PeerCellStyle.desktopDialog : PeerCellStyle.dialog);
  }

  void _configure(RenderPeerCell box, BuildContext context) {
    box
      ..configure(
        (
          id: id,
          title: title,
          subtitle: subtitle,
          draftPrefix: draftPrefix,
          avatar: avatar,
          time: time,
          unread: unread,
          selected: selected,
          muted: muted,
          mentioned: mentioned,
          pinned: pinned,
          desktopKind: desktopKind,
        ),
        _style(context, contact),
        (
          scale: MediaQuery.textScalerOf(context),
          direction: Directionality.of(context),
          locale: Localizations.maybeLocaleOf(context),
        ),
        createLocalImageConfiguration(context),
      )
      ..setKeyboardSelection(keyboardSelection)
      ..setPalette(TgTheme.of(context))
      ..setActions(
        onTap,
        onContextMenu == null
            ? onLongPress
            : () => onContextMenu!(context, null),
        onSecondaryAt: onContextMenu == null
            ? null
            : (pos) => onContextMenu!(context, pos),
      );
  }

  @override
  RenderPeerCell createRenderObject(BuildContext context) {
    final box = RenderPeerCell();
    _configure(box, context);
    return box;
  }

  @override
  void updateRenderObject(BuildContext context, RenderPeerCell renderObject) =>
      _configure(renderObject, context);
}
