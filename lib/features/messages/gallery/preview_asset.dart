import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../l10n/strings.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../media/photo_zoom.dart';
import '../video/controls.dart';
import 'thumbnail_size.dart';

/// 相邻项目只读预览图；只有当前视频占用播放器。
class GalleryPreviewAsset extends StatefulWidget {
  const GalleryPreviewAsset({
    required this.asset,
    required this.active,
    required this.strings,
    required this.onZoomChanged,
    super.key,
  });

  final AssetEntity asset;
  final bool active;
  final Strings strings;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<GalleryPreviewAsset> createState() => _GalleryPreviewAssetState();
}

class _GalleryPreviewAssetState extends State<GalleryPreviewAsset> {
  late final _thumbnail = widget.asset.thumbnailDataWithSize(
    galleryThumbnailSize(widget.asset, 1024),
  );
  static const _white = Color(0xffffffff);

  @override
  Widget build(BuildContext context) {
    if (widget.active && widget.asset.type == AssetType.video) {
      return _GalleryVideo(widget.asset, widget.strings);
    }
    return FutureBuilder(
      future: _thumbnail,
      builder: (_, snapshot) {
        if (snapshot.data case final bytes?) {
          if (widget.active && widget.asset.type == AssetType.image) {
            return ChatPhotoZoom(
              image: MemoryImage(bytes),
              semanticLabel: widget.strings('attachmentPhoto'),
              onZoomChanged: widget.onZoomChanged,
              errorBuilder: (_, _, _) => _failure(widget.strings),
            );
          }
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
  Player? _player;
  VideoController? _controller;
  bool _ready = false, _failed = false;
  double _aspectRatio = 16 / 9;

  @override
  void initState() {
    super.initState();
    final aw = widget.asset.width;
    final ah = widget.asset.height;
    if (aw > 0 && ah > 0) _aspectRatio = aw / ah;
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
      final player = _player = Player();
      _controller = VideoController(player);
      await player.setPlaylistMode(PlaylistMode.none);
      await player.open(Media(file.path), play: false);
      if (mounted) setState(() => _ready = true);
    } catch (_) {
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
            aspectRatio: _aspectRatio,
            child: Video(
              controller: _controller!,
              controls: NoVideoControls,
              fill: const Color(0xff000000),
              fit: BoxFit.contain,
            ),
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
