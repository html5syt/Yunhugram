import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'transfer.dart';

/// 全屏照片与聊天缩略图共用同一套 CDN 规则，并实时上报字节级下载进度供气泡绘制圆形进度环。
class ChatPhoto extends ImageProvider<ChatPhoto> {
  const ChatPhoto(this.uri);

  final Uri uri;

  @override
  Future<ChatPhoto> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(ChatPhoto key, ImageDecoderCallback decode) {
    final chunks = StreamController<ImageChunkEvent>();
    return MultiFrameImageStreamCompleter(
      codec: _decode(decode, chunks),
      chunkEvents: chunks.stream,
      scale: 1,
    );
  }

  Future<ui.Codec> _decode(
    ImageDecoderCallback decode,
    StreamController<ImageChunkEvent> chunks,
  ) async {
    final transfer = ChatMediaTransfer();
    try {
      final bytes = await transfer.bytes(
        uri,
        limit: 40 * 1024 * 1024,
        onBytes: (received, total) {
          if (!chunks.isClosed) {
            chunks.add(
              ImageChunkEvent(
                cumulativeBytesLoaded: received,
                expectedTotalBytes: total > 0 ? total : null,
              ),
            );
          }
        },
      );
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } finally {
      transfer.close();
      unawaited(chunks.close());
    }
  }

  @override
  bool operator ==(Object other) => other is ChatPhoto && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;
}
