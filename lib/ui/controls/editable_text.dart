import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../button.dart';
import '../theme/theme.dart';

/// 全局统一可交互输入框（替代裸 `EditableText`，不使用 material/cupertino）：
/// - 内置 `TextSelectionGestureDetectorBuilder` 与 `rendererIgnoresPointer: true`，
///   确保桌面端鼠标拖选、双击选词、三击选行、Shift+点击扩选，以及移动端长按/手指拖动手柄选择文字一律可用；
/// - 内置 Telegram 风格水滴选区手柄与悬浮剪切/复制/粘贴/全选菜单；
/// - 自动兜底可见的 `selectionColor`，避免未传选区高亮色时拖选不可见。
class TgEditableText extends StatefulWidget {
  const TgEditableText({
    required this.controller,
    required this.focusNode,
    required this.style,
    required this.cursorColor,
    required this.backgroundCursorColor,
    this.editableTextKey,
    this.readOnly = false,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.autofocus = false,
    this.expands = false,
    this.selectAllOnFocus,
    this.minLines,
    this.maxLines = 1,
    this.cursorWidth = 2.0,
    this.cursorRadius,
    this.selectionColor,
    this.textAlign = TextAlign.start,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.inputFormatters,
    this.scrollPhysics,
    this.onChanged,
    this.onEditingComplete,
    this.onSubmitted,
    this.onTapOutside,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final TextStyle style;
  final Color cursorColor;
  final Color backgroundCursorColor;
  final GlobalKey<EditableTextState>? editableTextKey;
  final bool readOnly;
  final bool obscureText;
  final bool autocorrect;
  final bool enableSuggestions;
  final bool autofocus;
  final bool expands;
  final bool? selectAllOnFocus;
  final int? minLines;
  final int? maxLines;
  final double cursorWidth;
  final Radius? cursorRadius;
  final Color? selectionColor;
  final TextAlign textAlign;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final ScrollPhysics? scrollPhysics;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onEditingComplete;
  final ValueChanged<String>? onSubmitted;
  final TapRegionCallback? onTapOutside;

  @override
  State<TgEditableText> createState() => _TgEditableTextState();
}

class _TgEditableTextState extends State<TgEditableText>
    implements TextSelectionGestureDetectorBuilderDelegate {
  late GlobalKey<EditableTextState> _internalKey;
  late TextSelectionGestureDetectorBuilder _gestureBuilder;

  @override
  GlobalKey<EditableTextState> get editableTextKey =>
      widget.editableTextKey ?? _internalKey;

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => true;

  @override
  void initState() {
    super.initState();
    _internalKey = GlobalKey<EditableTextState>();
    _gestureBuilder = TextSelectionGestureDetectorBuilder(delegate: this);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.dependOnInheritedWidgetOfExactType<TgTheme>();
    final palette = theme?.palette;
    final resolvedSelectionColor =
        widget.selectionColor ??
        palette?.outlineField.selection ??
        const Color(0x4D3390EC);
    final handleColor = palette?.accentText ?? widget.cursorColor;
    final hasOverlay = Overlay.maybeOf(context) != null;

    return _gestureBuilder.buildGestureDetector(
      behavior: HitTestBehavior.translucent,
      child: EditableText(
        key: editableTextKey,
        controller: widget.controller,
        focusNode: widget.focusNode,
        style: widget.style,
        cursorColor: widget.cursorColor,
        backgroundCursorColor: widget.backgroundCursorColor,
        selectionColor: resolvedSelectionColor,
        selectionControls: hasOverlay
            ? _TgEditableSelectionControls(accentColor: handleColor)
            : null,
        contextMenuBuilder: hasOverlay
            ? (ctx, editableState) => _TgEditableContextMenu(
                state: editableState,
                palette: palette,
              )
            : null,
        rendererIgnoresPointer: true,
        enableInteractiveSelection: true,
        readOnly: widget.readOnly,
        obscureText: widget.obscureText,
        autocorrect: widget.autocorrect,
        enableSuggestions: widget.enableSuggestions,
        autofocus: widget.autofocus,
        expands: widget.expands,
        selectAllOnFocus: widget.selectAllOnFocus,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        cursorWidth: widget.cursorWidth,
        cursorRadius: widget.cursorRadius,
        textAlign: widget.textAlign,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        textCapitalization: widget.textCapitalization,
        autofillHints: widget.autofillHints,
        inputFormatters: widget.inputFormatters,
        scrollPhysics: widget.scrollPhysics,
        onChanged: widget.onChanged,
        onEditingComplete: widget.onEditingComplete,
        onSubmitted: widget.onSubmitted,
        onTapOutside: widget.onTapOutside,
      ),
    );
  }
}

class _TgEditableContextMenu extends StatelessWidget {
  const _TgEditableContextMenu({required this.state, required this.palette});

  final EditableTextState state;
  final TgPalette? palette;

  @override
  Widget build(BuildContext context) {
    final anchors = state.contextMenuAnchors;
    final media = MediaQuery.sizeOf(context);
    final isZh = Localizations.maybeLocaleOf(context)?.languageCode != 'en';
    final hasSelection =
        !state.textEditingValue.selection.isCollapsed && !state.widget.obscureText;
    final canEdit = !state.widget.readOnly;
    final hasText = state.textEditingValue.text.isNotEmpty;

    final actions = <(String, VoidCallback)>[
      if (hasSelection && canEdit)
        (
          isZh ? '剪切' : 'Cut',
          () => state.cutSelection(SelectionChangedCause.toolbar),
        ),
      if (hasSelection)
        (
          isZh ? '复制' : 'Copy',
          () => state.copySelection(SelectionChangedCause.toolbar),
        ),
      if (canEdit)
        (
          isZh ? '粘贴' : 'Paste',
          () => state.pasteText(SelectionChangedCause.toolbar),
        ),
      if (hasText)
        (
          isZh ? '全选' : 'Select All',
          () => state.selectAll(SelectionChangedCause.toolbar),
        ),
    ];
    if (actions.isEmpty) return const SizedBox.shrink();

    const toolbarHeight = 40.0;
    final toolbarWidth = (actions.length * 64.0 + 16.0).clamp(112.0, 280.0);
    final anchor = anchors.primaryAnchor;
    final left = (anchor.dx - toolbarWidth / 2)
        .clamp(8.0, math.max(8.0, media.width - toolbarWidth - 8.0))
        .toDouble();
    final preferTop = anchor.dy - toolbarHeight - 10.0;
    final top = preferTop >= 12.0
        ? preferTop
        : math
              .min(media.height - toolbarHeight - 12.0, anchor.dy + 12.0)
              .toDouble();
    final isDark = palette?.brightness == Brightness.dark;
    final surface = palette?.panel.surface ?? const Color(0xFFFFFFFF);
    final divider = palette?.divider ?? const Color(0xFFD9D9D9);
    final ink = palette?.primaryText ?? const Color(0xFF1A1D21);

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: divider, width: 0.7),
              boxShadow: [
                BoxShadow(
                  color: isDark
                      ? const Color(0x66000000)
                      : const Color(0x26000000),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in actions)
                    TgButton(
                      label: item.$1,
                      radius: 7,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      onPressed: item.$2,
                      child: Text(
                        item.$1,
                        style: Tg.text(
                          13.5,
                          color: ink,
                          weight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TgEditableSelectionControls extends TextSelectionControls {
  _TgEditableSelectionControls({required this.accentColor});

  final Color accentColor;
  static const double _handleSize = 20.0;

  @override
  Size getHandleSize(double textLineHeight) =>
      const Size(_handleSize, _handleSize);

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) =>
      switch (type) {
        TextSelectionHandleType.left => const Offset(_handleSize, 0),
        TextSelectionHandleType.right => Offset.zero,
        TextSelectionHandleType.collapsed => const Offset(_handleSize / 2, 0),
      };

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    final handle = SizedBox(
      width: _handleSize,
      height: _handleSize,
      child: CustomPaint(
        painter: _TgEditableHandlePainter(type: type, color: accentColor),
      ),
    );
    if (onTap == null) return handle;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: handle,
    );
  }

  @override
  Widget buildToolbar(
    BuildContext context,
    Rect globalEditableRegion,
    double textLineHeight,
    Offset selectionMidpoint,
    List<TextSelectionPoint> endpoints,
    TextSelectionDelegate delegate,
    ValueListenable<ClipboardStatus>? clipboardStatus,
    Offset? lastSecondaryTapDownPosition,
  ) => const SizedBox.shrink();
}

class _TgEditableHandlePainter extends CustomPainter {
  const _TgEditableHandlePainter({required this.type, required this.color});

  final TextSelectionHandleType type;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    final r = size.width / 2;
    canvas.drawCircle(Offset(r, r), r * 0.82, paint);
    switch (type) {
      case TextSelectionHandleType.left:
        canvas.drawRect(Rect.fromLTWH(r, 0, r * 0.82, r), paint);
      case TextSelectionHandleType.right:
        canvas.drawRect(
          Rect.fromLTWH(size.width * 0.18, 0, r * 0.82, r),
          paint,
        );
      case TextSelectionHandleType.collapsed:
        final path = Path()
          ..moveTo(r, 0)
          ..lineTo(r + r * 0.65, r * 0.7)
          ..lineTo(r - r * 0.65, r * 0.7)
          ..close();
        canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_TgEditableHandlePainter old) =>
      old.type != type || old.color != color;
}
