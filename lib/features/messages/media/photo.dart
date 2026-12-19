import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import 'transfer.dart';

String? _resolvedCacheDirPath;

/// 返回聊天媒体磁盘缓存目录，确保缩略图加载与桌面悬浮查看器共享同一路径。
Future<Directory> chatMediaCacheDirectory() async {
  final cached = _resolvedCacheDirPath;
  if (cached != null && cached.isNotEmpty) {
    final dir = Directory(cached);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }
  Directory root;
  try {
    root = await getTemporaryDirectory();
  } catch (_) {
    root = Directory.systemTemp;
  }
  final dir = Directory(
    '${root.path}${Platform.pathSeparator}yunhugram_cache',
  );
  if (!await dir.exists()) await dir.create(recursive: true);
  _resolvedCacheDirPath = dir.path;
  return dir;
}

String _mediaCacheFileName(Uri uri) {
  final hash = uri.toString().hashCode.toUnsigned(32).toRadixString(16);
  return 'media_$hash.img';
}

/// 同步检查某个媒体地址是否已缓存在本地磁盘，命中时可在数毫秒内直接打开原生悬浮查看器。
File? chatMediaCachedFileSync(Uri uri) {
  if (uri.scheme == 'file') {
    try {
      final f = File.fromUri(uri);
      return f.existsSync() && f.lengthSync() > 0 ? f : null;
    } catch (_) {
      return null;
    }
  }
  final name = _mediaCacheFileName(uri);
  final candidates = <String>[
    if (_resolvedCacheDirPath != null && _resolvedCacheDirPath!.isNotEmpty)
      _resolvedCacheDirPath!,
    '${Directory.systemTemp.path}${Platform.pathSeparator}yunhugram_cache',
  ];
  for (final dirPath in candidates) {
    try {
      final file = File('$dirPath${Platform.pathSeparator}$name');
      if (file.existsSync() && file.lengthSync() > 0) return file;
    } catch (_) {}
  }
  return null;
}

/// 将已下载的图片字节写入共享磁盘缓存，供下次展示及原生悬浮查看器直接复用。
Future<void> saveChatMediaCacheBytes(Uri uri, Uint8List bytes) async {
  if (bytes.isEmpty || (uri.scheme != 'http' && uri.scheme != 'https')) return;
  try {
    final dir = await chatMediaCacheDirectory();
    final target = File(
      '${dir.path}${Platform.pathSeparator}${_mediaCacheFileName(uri)}',
    );
    if (await target.exists() && await target.length() == bytes.length) return;
    final tmp = File(
      '${target.path}.tmp.${DateTime.now().microsecondsSinceEpoch}',
    );
    await tmp.writeAsBytes(bytes, flush: false);
    try {
      await tmp.rename(target.path);
    } catch (_) {
      await target.writeAsBytes(bytes, flush: false);
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
    }
  } catch (_) {}
}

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
    final cached = chatMediaCachedFileSync(uri);
    if (cached != null) {
      try {
        final bytes = await cached.readAsBytes();
        if (bytes.isNotEmpty) {
          if (!chunks.isClosed) {
            chunks.add(
              ImageChunkEvent(
                cumulativeBytesLoaded: bytes.length,
                expectedTotalBytes: bytes.length,
              ),
            );
          }
          unawaited(chunks.close());
          return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
        }
      } catch (_) {}
    }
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
      unawaited(saveChatMediaCacheBytes(uri, bytes));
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
