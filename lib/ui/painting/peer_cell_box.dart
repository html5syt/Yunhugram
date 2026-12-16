import 'dart:math' as math;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../theme/theme.dart';
import 'avatar_image.dart';
import 'avatar_layout.dart';
import 'cell_box.dart';
import 'cell_image.dart';
import 'desktop_contact_style.dart';
import 'desktop_dialog_style.dart';
import 'desktop_text.dart';
import 'peer_cell_badges.dart';
import 'peer_cell_style.dart';
import 'text_layout.dart';


export 'peer_cell_style.dart';

part 'peer_cell_paint.dart';

typedef PeerCellData = ({
  String id,
  String title,
  String subtitle,
  String draftPrefix,
  String avatar,
  String time,
  int unread,
  bool selected,
  bool muted,
  bool mentioned,
  bool pinned,
  DesktopDialogKind desktopKind,
});

/// 分开处理行的测量、图片和绘制。列表移除该行时停止监听图片。
class RenderPeerCell extends TgCellBox implements MouseTrackerAnnotation {
  PeerCellData? _data;
  TgPalette _palette = TgTheme.day;
  late PeerCellStyle _style;
  late CellEnvironment _env;
  late ImageConfiguration _configuration;
  final _title = TgTextLayout(),
      _draftPrefix = TgTextLayout(),
      _subtitle = TgTextLayout(),
      _time = TgTextLayout();
  final _avatar = AvatarLayout();
  final _paint = Paint();
  late final _image = TgCellImage(markNeedsPaint),
      _mute = TgCellImage(markNeedsPaint),
      _typeIcon = TgCellImage(markNeedsPaint);
  late final _badges = PeerCellBadges(markNeedsPaint);
  double _dateTop = 0;
  bool _hovered = false, _highlighted = false;
  ValueListenable<String?>? _keyboardSelection;

  bool get _desktopDialog => _style == PeerCellStyle.desktopDialog;

  bool get _desktopPeer => _style == PeerCellStyle.desktopPeer;

  @override
  bool get validForMouseTracker => attached && (_desktopDialog || _desktopPeer);

  @override
  MouseCursor get cursor => MouseCursor.defer;

  @override
  PointerEnterEventListener get onEnter => _handleEnter;

  @override
  PointerExitEventListener get onExit => _handleExit;

  void _handleEnter(PointerEnterEvent event) => _setHovered(true);
  void _handleExit(PointerExitEvent event) => _setHovered(false);

  void _setHovered(bool value) {
    if (_hovered == value) return;
    _hovered = value;
    _updateHighlight();
  }

  /// 键盘和鼠标共用悬停配色，不改变当前聊天的选中样式。
  void setKeyboardSelection(ValueListenable<String?>? selection) {
    if (identical(_keyboardSelection, selection)) return;
    if (attached) _keyboardSelection?.removeListener(_updateHighlight);
    _keyboardSelection = selection;
    if (attached) selection?.addListener(_updateHighlight);
    _updateHighlight();
  }

  void _updateHighlight() {
    final key = _keyboardSelection?.value;
    final next = key == null ? _hovered : key == _data!.id;
    if (_highlighted == next) return;
    _highlighted = next;
    if (!_data!.selected) markNeedsPaint();
  }

  /// 主题改变只重绘，保留行高、文字位置和图片监听。
  void setPalette(TgPalette palette) {
    if (_palette == palette) return;
    _palette = palette;
    markNeedsPaint();
  }

  void configure(
    PeerCellData data,
    PeerCellStyle style,
    CellEnvironment env,
    ImageConfiguration configuration,
  ) {
    final old = _data;
    final changed = old == null || _style != style || _env != env;
    final imagesChanged =
        old == null ||
        _style != style ||
        _configuration != configuration ||
        old.avatar != data.avatar ||
        (style == PeerCellStyle.desktopDialog
            ? old.desktopKind != data.desktopKind
            : old.muted != data.muted || old.mentioned != data.mentioned);
    if (!changed && old == data && !imagesChanged) return;
    if (old != null && _style != style) _hovered = false;
    _data = data;
    _updateHighlight();
    _style = style;
    _env = env;
    _configuration = configuration;
    if (attached && imagesChanged) _bindImages();
    if (changed ||
        old.id != data.id ||
        old.title != data.title ||
        old.subtitle != data.subtitle ||
        old.time != data.time ||
        old.unread != data.unread ||
        old.mentioned != data.mentioned ||
        (_desktopDialog
            ? old.desktopKind != data.desktopKind
            : old.muted != data.muted)) {
      markNeedsLayout();
    }
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  void _bindImages() {
    final data = _data!;
    _image.bind(
      peerAvatarImage(
        data.avatar,
        _style.avatarSize,
        _configuration.devicePixelRatio ?? 1,
      ),
      _configuration,
    );
    _mute.bind(
      !_desktopDialog && data.muted
          ? const AssetImage('assets/telegram/msg_mute.webp')
          : null,
      _configuration,
    );
    _badges.mentionImage.bind(
      !_desktopDialog && data.mentioned
          ? const AssetImage('assets/telegram/msg_mention.webp')
          : null,
      _configuration,
    );
    _typeIcon.bind(
      _desktopDialog ? data.desktopKind.image : null,
      _configuration,
    );
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _bindImages();
    _keyboardSelection?.addListener(_updateHighlight);
    _updateHighlight();
  }

  @override
  void detach() {
    _image.unbind();
    _mute.unbind();
    _badges.mentionImage.unbind();
    _typeIcon.unbind();
    _keyboardSelection?.removeListener(_updateHighlight);
    _hovered = false;
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(constraints.maxWidth, _style.extent(_env.scale)),
  );

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    final data = _data!, style = _style;
    final width = size.width - style.textX - style.trailing;
    _avatar.layout(
      data.id,
      data.title,
      style.avatarSize,
      _env,
      desktop: _desktopPeer,
    );
    _badges.layout(
      unread: data.unread,
      mentioned: data.mentioned,
      style: style,
      env: _env,
      availableWidth: width,
    );
    if (_desktopDialog) {
      _layoutDesktopDialog(data, width);
    } else {
      _layoutOtherRow(data, width);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      _paintCell(context, offset);

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final data = _data!;
    config.textDirection = _env.direction;
    config.label = [
      data.title,
      if (data.subtitle.isNotEmpty) data.subtitle,
      if (data.time.isNotEmpty) data.time,
      if (data.unread > 0) '${data.unread}',
    ].join(', ');
    config.isSelected = data.selected;
  }

  @override
  void dispose() {
    _avatar.dispose();
    _title.dispose();
    _draftPrefix.dispose();
    _subtitle.dispose();
    _time.dispose();
    _badges.dispose();
    super.dispose();
  }
}
