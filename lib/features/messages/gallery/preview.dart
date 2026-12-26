import 'dart:async';
import '../../../ui/controls/editable_text.dart';

import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';
import '../media/viewer_chrome.dart';
import '../media/viewer_transition.dart';
import 'preview_asset.dart';
import 'selection_mark.dart';

/// 与相册网格共享选中顺序；取消再选会移动到末尾。
void toggleGallerySelection(
  Map<String, AssetEntity> chosen,
  AssetEntity asset,
  int limit,
) {
  if (chosen.remove(asset.id) == null && chosen.length < limit) {
    chosen[asset.id] = asset;
  }
}

/// 返回 true 表示确认发送；返回相册时保留已经勾选的项目。
Future<bool?> showGalleryPreview(
  BuildContext context,
  Strings strings, {
  required List<AssetEntity> assets,
  required int initialIndex,
  required Map<String, AssetEntity> chosen,
  required int selectionLimit,
  required Future<void> Function() loadMore,
  required MediaTransitionOrigin? Function(AssetEntity) originFor,
  TextEditingController? captionController,
}) {
  var current = initialIndex;
  return pushMediaViewer<bool>(
    context,
    origin: () => originFor(assets[current]),
    builder: (_) => _GalleryPreview(
      strings,
      assets,
      initialIndex,
      chosen,
      selectionLimit,
      loadMore,
      (index) => current = index,
      captionController: captionController,
    ),
  );
}

class _GalleryPreview extends StatefulWidget {
  const _GalleryPreview(
    this.s,
    this.assets,
    this.initialIndex,
    this.chosen,
    this.selectionLimit,
    this.loadMore,
    this.onPageChanged, {
    this.captionController,
  });

  final Strings s;
  final List<AssetEntity> assets;
  final Map<String, AssetEntity> chosen;
  final int initialIndex, selectionLimit;
  final Future<void> Function() loadMore;
  final ValueChanged<int> onPageChanged;
  final TextEditingController? captionController;

  @override
  State<_GalleryPreview> createState() => _GalleryPreviewState();
}

class _GalleryPreviewState extends State<_GalleryPreview> {
  late int _index = widget.initialIndex;
  late final _pages = PageController(initialPage: _index);
  final _captionFocus = FocusNode();
  bool _loadingMore = false, _zoomed = false;

  AssetEntity get _current => widget.assets[_index];

  @override
  void initState() {
    super.initState();
    // 首帧后才允许预览触发下层相册的刷新。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadNearEnd());
    });
  }

  Future<void> _loadNearEnd() async {
    if (_loadingMore || _index + 4 < widget.assets.length) return;
    _loadingMore = true;
    final previous = widget.assets.length;
    try {
      await widget.loadMore();
      if (mounted && previous != widget.assets.length) setState(() {});
    } finally {
      _loadingMore = false;
    }
  }

  void _send() {
    if (widget.chosen.isEmpty) {
      widget.chosen[_current.id] = _current;
    }
    Navigator.pop(context, true);
  }

  @override
  void dispose() {
    _captionFocus.dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final palette = TgTheme.of(context);
    final order =
        widget.chosen.keys.indexed
            .firstWhere(
              (entry) => entry.$2 == _current.id,
              orElse: () => (-1, ''),
            )
            .$1 +
        1;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final count = widget.chosen.length;
    final sendLabel = count == 0 ? s('send') : '${s('send')} ($count)';
    return ChatMediaViewer(
      strings: s,
      title: s('gallery'),
      footer: Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          0,
          12,
          12 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (widget.captionController case final cap?)
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xb3141b22),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0x33ffffff),
                      width: 0.7,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: cap,
                      builder: (_, val, _) => Stack(
                        alignment: AlignmentDirectional.centerStart,
                        children: [
                          if (val.text.isEmpty)
                            IgnorePointer(
                              child: Text(
                                s('addCaption'),
                                style: Tg.text(14.5, color: const Color(0x99ffffff)),
                              ),
                            ),
                          TgEditableText(
                            controller: cap,
                            focusNode: _captionFocus,
                            maxLines: 3,
                            minLines: 1,
                            style: Tg.text(14.5, color: const Color(0xffffffff)),
                            cursorColor: palette.accentText,
                            backgroundCursorColor: const Color(0x55ffffff),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              const Spacer(),
            const SizedBox(width: 10),
            TgButton(
              label: sendLabel,
              filled: true,
              radius: 25,
              padding: EdgeInsets.zero,
              onPressed: _send,
              child: const SizedBox.square(
                dimension: 50,
                child: Center(
                  child: TgIcon('msg_send', color: Color(0xffffffff)),
                ),
              ),
            ),
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pages,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            itemCount: widget.assets.length,
            onPageChanged: (index) {
              widget.onPageChanged(index);
              setState(() {
                _zoomed = false;
                _index = index;
              });
              unawaited(_loadNearEnd());
            },
            itemBuilder: (_, index) => GalleryPreviewAsset(
              key: ValueKey(widget.assets[index].id),
              asset: widget.assets[index],
              strings: s,
              active: _index == index,
              onZoomChanged: (zoomed) {
                if (_index == index) setState(() => _zoomed = zoomed);
              },
            ),
          ),
          PositionedDirectional(
            top: landscape ? 61 : 71,
            end: 11,
            child: Semantics(
              checked: order != 0,
              child: TgButton(
                label: s(order == 0 ? 'gallerySelect' : 'galleryDeselect'),
                padding: EdgeInsets.zero,
                onPressed: () => setState(
                  () => toggleGallerySelection(
                    widget.chosen,
                    _current,
                    widget.selectionLimit,
                  ),
                ),
                child: SizedBox.square(
                  dimension: 34,
                  child: Center(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: order == 0 ? 0 : 1),
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      builder: (_, amount, _) => CustomPaint(
                        size: const Size.square(28),
                        painter: GallerySelectionMark(
                          order,
                          amount,
                          palette.floating.fill,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
