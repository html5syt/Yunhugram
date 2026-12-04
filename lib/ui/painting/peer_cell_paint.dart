part of 'peer_cell_box.dart';

/// 会话行与联系人行的布局计算及画布绘制实现。
extension _PeerCellPaint on RenderPeerCell {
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


  void _paintCell(PaintingContext context, Offset offset) {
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

}
