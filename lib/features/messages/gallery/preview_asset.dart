import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import '../../../l10n/strings.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme.dart';
import '../video/controls.dart';

/// 相邻项目只读预览图；只有当前视频占用播放器。
class GalleryPreviewAsset extends StatefulWidget {
  const GalleryPreviewAsset({
    required this.asset,
    required this.active,
    required this.strings,
    super.key,
  });

  final AssetEntity asset;
  final bool active;
  final Strings strings;

  @override
  State<GalleryPreviewAsset> createState() => _GalleryPreviewAssetState();
}

class _GalleryPreviewAssetState extends State<GalleryPreviewAsset> {
  late final _thumbnail = widget.asset.thumbnailDataWithSize(_previewSize());
  static const _white = Color(0xffffffff);

  ThumbnailSize _previewSize() {
    final size = widget.asset.orientatedSize;
    if (size.isEmpty) return const ThumbnailSize.square(1024);
    final scale = math.min(1.0, 1024 / size.longestSide);
    return ThumbnailSize(
      math.max(1, (size.width * scale).round()),
      math.max(1, (size.height * scale).round()),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.active && widget.asset.type == AssetType.video) {
      return _GalleryVideo(widget.asset, widget.strings);
    }
    return FutureBuilder(
      future: _thumbnail,
      builder: (_, snapshot) {
        if (snapshot.data case final bytes?) {
          return Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => _failure(widget.strings),
          );
        }
        if (snapshot.connectionState == ConnectionState.done) {
          return _failure(widget.strings);
        }
        return const Center(child: TgProgress(color: _white));
      },
    );
  }
}

class _GalleryVideo extends StatefulWidget {
  const _GalleryVideo(this.asset, this.s);
  final AssetEntity asset;
  final Strings s;

  @override
  State<_GalleryVideo> createState() => _GalleryVideoState();
}

class _GalleryVideoState extends State<_GalleryVideo> {
  VideoPlayerController? _player;
  bool _ready = false, _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      final file = await widget.asset.file;
      if (!mounted) return;
      if (file == null) {
        setState(() => _failed = true);
        return;
      }
      final player = _player = VideoPlayerController.file(file);
      await player.initialize();
      if (mounted) setState(() => _ready = true);
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    unawaited(_player?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return _failure(widget.s);
    if (!_ready) {
      return const Center(child: TgProgress(color: Color(0xffffffff)));
    }
    final player = _player!;
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: player.value.aspectRatio,
            child: VideoPlayer(player),
          ),
        ),
        PositionedDirectional(
          start: 0,
          end: 76,
          bottom: 12,
          child: VideoControls(player: player, strings: widget.s),
        ),
      ],
    );
  }
}

Widget _failure(Strings s) => Center(
  child: Text(
    s('attachmentOpenFailed'),
    style: Tg.text(16, color: const Color(0xffffffff)),
  ),
);
