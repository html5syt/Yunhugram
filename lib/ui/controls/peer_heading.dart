import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../painting/avatar_image.dart';
import '../painting/avatar_layout.dart';
import '../painting/cell_image.dart';
import '../painting/desktop_text.dart';
import '../painting/text_layout.dart';
import '../theme/theme.dart';

/// 单栏桌面聊天显示头像，多栏桌面主窗口只显示标题。
enum TgPeerHeadingStyle { androidGlass, desktopSingle, desktopSplit }

/// 自绘对象标题和头像。切换配色或收到头像图片时只重绘。
class TgPeerHeading extends LeafRenderObjectWidget {
  const TgPeerHeading({
    required this.id,
    required this.title,
    required this.avatar,
    this.subtitle = '',
    this.trailingInset = 0,
    this.style = TgPeerHeadingStyle.androidGlass,
    this.drawAvatar = true,
    super.key,
  });

  final String id, title, avatar, subtitle;
  final double trailingInset;
  final TgPeerHeadingStyle style;
  final bool drawAvatar;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _PeerHeadingBox()..configure(this, context);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _PeerHeadingBox).configure(this, context);
}

class _PeerHeadingBox extends RenderBox {
  static const _desktopAvatarLeft = TgDesktopHistoryGeometry.backWidth + 2;
  static const _desktopTitleWithAvatar =
      TgDesktopHistoryGeometry.backWidth + 52;

  bool get _desktop => _style != TgPeerHeadingStyle.androidGlass;
  bool get _showAvatar => _drawAvatar && _style != TgPeerHeadingStyle.desktopSplit;
  double get _titleLeft => switch (_style) {
    TgPeerHeadingStyle.androidGlass => 2 + _dp(49.66),
    TgPeerHeadingStyle.desktopSingle => _desktopTitleWithAvatar,
    TgPeerHeadingStyle.desktopSplit => 17,
  };
  double get _titleRight => (_desktop ? 8 : 10) + _trailingInset;
  double get _avatarLeft => _desktop ? _desktopAvatarLeft : 3;

  double get _density => _imageConfiguration.devicePixelRatio ?? 1;
  double _dp(double n) => (n * _density).ceil() / _density;
  // 安卓玻璃顶栏的头像减去两个物理像素，而不是两个逻辑像素。
  double get _avatarSize => _desktop ? 42 : _dp(42) - 2 / _density;
  final _androidTitle = TgTextLayout.fadingLine();
  final _desktopTitle = TgTextLayout();
  final _subtitle = TgTextLayout();
  TgTextLayout get _title => _desktop ? _desktopTitle : _androidTitle;
  final _fallback = AvatarLayout();
  final _paint = Paint();
  late final _image = TgCellImage(markNeedsPaint);
  late ImageConfiguration _imageConfiguration;
  late CellEnvironment _environment;
  late TgPeerHeadingStyle _style;
  late Color _ink, _subInk;
  Color? _surface;
  String? _id, _titleText, _url;
  String _subtitleText = '';
  double _trailingInset = 0;
  bool _drawAvatar = true;

  void configure(TgPeerHeading widget, BuildContext context) {
    final configuration = createLocalImageConfiguration(context);
    final environment = (
      scale: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    final palette = TgTheme.of(context);
    final android = widget.style == TgPeerHeadingStyle.androidGlass;
    final ink = android ? palette.bar.title : palette.desktopHeader.title;
    final subInk = palette.secondaryText;
    final surface = android ? null : palette.desktopHeader.surface;
    final first = _id == null;
    final titleChanged = _titleText != widget.title;
    final subtitleChanged = _subtitleText != widget.subtitle;
    final trailingChanged = _trailingInset != widget.trailingInset;
    final directionChanged =
        first || _environment.direction != environment.direction;
    final styleChanged = first || widget.style != _style;
    final layoutChanged =
        styleChanged ||
        titleChanged ||
        subtitleChanged ||
        trailingChanged ||
        _id != widget.id ||
        environment != _environment ||
        configuration.devicePixelRatio != _imageConfiguration.devicePixelRatio;
    final drawAvatarChanged = _drawAvatar != widget.drawAvatar;
    final imageChanged =
        styleChanged ||
        drawAvatarChanged ||
        _url != widget.avatar ||
        configuration != _imageConfiguration;
    if (!first && (_ink != ink || _subInk != subInk || _surface != surface)) {
      markNeedsPaint();
    }
    _id = widget.id;
    _titleText = widget.title;
    _subtitleText = widget.subtitle;
    _trailingInset = widget.trailingInset;
    _url = widget.avatar;
    _ink = ink;
    _subInk = subInk;
    _surface = surface;
    _style = widget.style;
    _drawAvatar = widget.drawAvatar;
    _environment = environment;
    _imageConfiguration = configuration;
    if (layoutChanged) markNeedsLayout();
    if (imageChanged && attached) {
      _bindImage();
      markNeedsPaint();
    }
    if (titleChanged || directionChanged) markNeedsSemanticsUpdate();
  }

  void _bindImage() => _image.bind(
    _showAvatar ? peerAvatarImage(_url!, _avatarSize, _density) : null,
    _imageConfiguration,
  );

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _bindImage();
  }

  @override
  void detach() {
    _image.unbind();
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    final textWidth = (size.width - _titleLeft - _titleRight).clamp(0.0, double.infinity);
    _title.layout(
      _titleText!,
      _desktop
          ? tgDesktopText(14, const Color(0xff222222), semibold: true)
          : Tg.text(17.5, weight: FontWeight.w500),
      _environment,
      textWidth,
      fadeWidth: _desktop ? 0 : _dp(16),
    );
    if (_subtitleText.isNotEmpty) {
      _subtitle.layout(
        _subtitleText,
        _desktop
            ? tgDesktopText(13, const Color(0xff7f91a4))
            : Tg.text(12.5, color: const Color(0xff808384)),
        _environment,
        textWidth,
      );
    }
    if (_showAvatar) {
      _fallback.layout(
        _id!,
        _titleText!,
        _avatarSize,
        _environment,
        desktop: _desktop,
      );
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final surface = _surface;
    if (surface != null) {
      canvas.drawRect(offset & size, _paint..color = surface);
    }
    if (_showAvatar) {
      final avatar = Rect.fromLTWH(
        offset.dx + _fromStart(_avatarLeft, _avatarSize),
        offset.dy + (size.height - _avatarSize) / 2,
        _avatarSize,
        _avatarSize,
      );
      if (!_image.paint(canvas, avatar, oval: true)) {
        _fallback.paint(canvas, avatar, _paint);
      }
    }
    if (size.width > _titleLeft + _titleRight) {
      final hasSub = _subtitleText.isNotEmpty;
      final stackHeight = hasSub ? _title.height + 1 + _subtitle.height : _title.height;
      final topY = _desktop
          ? (hasSub ? 8.0 : (size.height - _title.height) / 2)
          : (size.height - stackHeight) / 2;
      _title.paint(
        canvas,
        offset + Offset(_fromStart(_titleLeft, _title.width), topY),
        color: _ink,
      );
      if (hasSub) {
        _subtitle.paint(
          canvas,
          offset +
              Offset(
                _fromStart(_titleLeft, _subtitle.width),
                _desktop ? 28.0 : topY + _title.height + 1,
              ),
          color: _subInk,
        );
      }
    }
  }

  double _fromStart(double start, double width) =>
      _desktop && _environment.direction == TextDirection.rtl
      ? size.width - start - width
      : start;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..isHeader = true
      ..label = _titleText!
      ..textDirection = _environment.direction;
  }

  @override
  void dispose() {
    _androidTitle.dispose();
    _desktopTitle.dispose();
    _subtitle.dispose();
    _fallback.dispose();
    super.dispose();
  }
}

/// Telegram Desktop 普通历史顶栏及其返回键尺寸。
abstract final class TgDesktopHistoryGeometry {
  static const height = 54.0;
  static const backWidth = 52.0;
}
