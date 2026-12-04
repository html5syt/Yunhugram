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

typedef PeerCellData = ({
  String id,
  String title,
  String subtitle,
  String avatar,
  String time,
  int unread,
  bool selected,
  bool muted,
  bool mentioned,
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

  void _layoutOtherRow(PeerCellData data, double width) {
    final style = _style;
    _dateTop = style.timeY;
    _time.layout(data.time, Tg.text(13, color: Tg.date), _env, width);
    _title.layout(
      data.title,
      _desktopPeer
          ? tgDesktopText(
              style.titleSize,
              DesktopContactColors.day.title,
              semibold: true,
            )
          : Tg.text(style.titleSize, weight: FontWeight.w500),
      _env,
      width - (_time.width > 0 ? _time.width + 7 : 0) - (data.muted ? 18 : 0),
    );
    _subtitle.layout(
      data.subtitle,
      _desktopPeer
          ? tgDesktopText(style.subtitleSize, DesktopContactColors.day.status)
          : Tg.text(style.subtitleSize, color: Tg.muted),
      _env,
      width - _badges.reservedWidth,
    );
  }

  void _layoutDesktopDialog(PeerCellData data, double width) {
    final style = _style;
    const palette = DesktopDialogPalette.normal;
    _time.layout(data.time, tgDesktopText(13, palette.detail), _env, width);
    _title.layout(
      data.title,
      tgDesktopText(style.titleSize, palette.title, semibold: true),
      _env,
      width - (_time.width > 0 ? _time.width + 5 : 0) - data.desktopKind.space,
    );
    _subtitle.layout(
      data.subtitle,
      tgDesktopText(style.subtitleSize, palette.detail),
      _env,
      width - _badges.reservedWidth,
    );
    _badges.alignToSubtitle(_subtitle.alphabeticBaseline);
    // 标题和日期共用基线。
    _dateTop =
        style.timeY + _title.alphabeticBaseline - _time.alphabeticBaseline;
  }

  double _x(double start, double width) =>
      _env.direction == TextDirection.ltr ? start : size.width - start - width;

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas, data = _data!, style = _style;
    final extra = style.extra(_env.scale);
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.clipRect(Offset.zero & size);
    final palette = _desktopDialog
        ? DesktopDialogPalette.resolve(
            _palette.brightness,
            selected: data.selected,
            hovered: _highlighted,
          )
        : null;
    final contact = _desktopPeer
        ? DesktopContactColors.resolve(_palette.brightness)
        : null;
    final highlighted = data.selected || _highlighted;
    final isDialog = style == PeerCellStyle.dialog;
    final dialog = _palette.dialogRow;
    if (palette != null || contact != null || data.selected) {
      canvas.drawRect(
        Offset.zero & size,
        _paint
          ..color =
              palette?.background ??
              contact?.row(highlighted) ??
              _palette.selectedRow,
      );
    }
    final rect = Rect.fromLTWH(
      _x(style.avatarX, style.avatarSize),
      style.avatarY + extra,
      style.avatarSize,
      style.avatarSize,
    );
    if (!_image.paint(canvas, rect, oval: true)) {
      _avatar.paint(canvas, rect, _paint);
    }
    final titleY = style == PeerCellStyle.contact && data.subtitle.isEmpty
        ? 19 + extra
        : style.titleY;
    final kind = _desktopDialog ? data.desktopKind : DesktopDialogKind.person;
    final titleStart = style.textX + kind.space;
    if (kind != DesktopDialogKind.person) {
      _typeIcon.paint(
        canvas,
        Rect.fromLTWH(
          _x(
            style.textX + DesktopDialogKind.leading,
            DesktopDialogKind.iconWidth,
          ),
          titleY + kind.top,
          DesktopDialogKind.iconWidth,
          kind.height,
        ),
        tint: palette!.title,
      );
    }
    _title.paint(
      canvas,
      Offset(_x(titleStart, _title.width), titleY),
      color:
          palette?.title ??
          contact?.title ??
          (isDialog ? dialog.title : _palette.primaryText),
    );
    _subtitle.paint(
      canvas,
      Offset(_x(style.textX, _subtitle.width), style.subtitleY + extra),
      color:
          palette?.detail ??
          contact?.detail(highlighted) ??
          (isDialog ? dialog.preview : _palette.secondaryText),
    );
    _time.paint(
      canvas,
      Offset(
        _x(size.width - style.trailing - _time.width, _time.width),
        _dateTop,
      ),
      color: palette?.date ?? dialog.date,
    );
    if (palette == null && data.muted) {
      _mute.paint(
        canvas,
        Rect.fromLTWH(
          _x(style.textX + _title.width + 4, 14),
          titleY + 2,
          14,
          14,
        ),
        tint: dialog.muteIcon,
      );
    }
    _badges.paint(
      canvas,
      _paint,
      rowWidth: size.width,
      muted: data.muted,
      desktop: palette,
      dialog: dialog,
    );
    if (style.dividerX != 0) {
      final pixel = 1 / (_configuration.devicePixelRatio ?? 1);
      final width = math.max(0.0, size.width - style.dividerX);
      canvas.drawRect(
        Rect.fromLTWH(
          _x(style.dividerX, width),
          size.height - pixel,
          width,
          pixel,
        ),
        _paint..color = _palette.divider,
      );
    }
    canvas.restore();
  }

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
    _subtitle.dispose();
    _time.dispose();
    _badges.dispose();
    super.dispose();
  }
}
