import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../attachment_kind.dart';

const _timeout = Duration(seconds: 30);

/// 由客户端读取 CDN，逐跳核验地址并保留云湖要求的来源请求头。
class ChatMediaTransfer {
  ChatMediaTransfer() : _client = HttpClient()..connectionTimeout = _timeout;

  final HttpClient _client;

  Future<HttpClientResponse> _open(Uri uri) async {
    for (var i = 0; i < 6; i++) {
      if (!validChatMediaUri(uri)) throw const FormatException();
      final request = await _client.getUrl(uri).timeout(_timeout);
      request.followRedirects = false;
      chatMediaHeaders.forEach(request.headers.set);
      final response = await request.close().timeout(_timeout);
      if (response.statusCode == HttpStatus.ok) return response;
      final location = response.isRedirect
          ? response.headers.value(HttpHeaders.locationHeader)
          : null;
      if (location == null) throw HttpException('HTTP ${response.statusCode}');
      unawaited(response.listen(null).cancel());
      uri = uri.resolve(location);
    }
    throw const HttpException('重定向次数过多');
  }

  Future<Uint8List> bytes(
    Uri uri, {
    required int limit,
    void Function(int received, int total)? onBytes,
  }) async {
    final response = await _open(uri);
    final total =
        response.compressionState ==
            HttpClientResponseCompressionState.decompressed
        ? -1
        : response.contentLength;
    if (total > limit) throw const FormatException();
    final buffer = BytesBuilder(copy: false);
    final clock = Stopwatch()..start();
    var lastUpdate = -60;
    onBytes?.call(0, total);
    await for (final chunk in response.timeout(_timeout)) {
      if (buffer.length + chunk.length > limit) throw const FormatException();
      buffer.add(chunk);
      final now = clock.elapsedMilliseconds;
      if (onBytes != null && now - lastUpdate >= 60) {
        lastUpdate = now;
        onBytes(buffer.length, total);
      }
    }
    if (buffer.isEmpty) throw const FormatException();
    onBytes?.call(buffer.length, total > 0 ? total : buffer.length);
    return buffer.takeBytes();
  }

  /// 下载大文件时只保留当前数据块，不整份载入内存。
  Future<String?> save(
    Uri uri,
    File file,
    void Function(double?) progress, {
    void Function(int received, int total)? onBytes,
  }) async {
    final response = await _open(uri);
    final total =
        response.compressionState ==
            HttpClientResponseCompressionState.decompressed
        ? -1
        : response.contentLength;
    final sink = file.openWrite();
    unawaited(
      sink.done.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    );
    var size = 0;
    final clock = Stopwatch()..start();
    var lastUpdate = -60;
    onBytes?.call(0, total);
    try {
      await sink.addStream(
        response.timeout(_timeout).map((chunk) {
          size += chunk.length;
          final now = clock.elapsedMilliseconds;
          if (now - lastUpdate >= 60) {
            lastUpdate = now;
            progress(total > 0 ? (size / total).clamp(0, 1) : null);
            onBytes?.call(size, total);
          }
          return chunk;
        }),
      );
    } finally {
      await sink.close();
    }
    if (size == 0 || total >= 0 && total != size) throw const FormatException();
    progress(1);
    onBytes?.call(size, total > 0 ? total : size);
    return response.headers.contentType?.mimeType;
  }

  void close() => _client.close(force: true);
}

/// 使用显示名保存，但不让远端名称指定目录或使用系统保留名。
String chatMediaFilename(ChatMedia media) {
  final tail = media.uri?.pathSegments.lastOrNull ?? '';
  var name = (media.name.trim().isEmpty ? tail : media.name)
      .trim()
      .replaceAll(
        RegExp(r'[\x00-\x1f\x7f<>:"/\\|?*\u202a-\u202e\u2066-\u2069]'),
        '_',
      )
      .replaceAll(RegExp(r'^\.+|[. ]+$'), '');
  if (name.isEmpty) {
    name = switch (media.kind) {
      ChatAttachmentKind.image => 'photo.jpg',
      ChatAttachmentKind.audio => 'audio.m4a',
      ChatAttachmentKind.video => 'video.mp4',
      ChatAttachmentKind.file => 'file',
    };
  }
  if (RegExp(
    r'^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³])(?:\.|$)',
    caseSensitive: false,
  ).hasMatch(name)) {
    name = '_$name';
  }
  // 保留扩展名，并为不同文件系统的文件名长度限制留出余量。
  final dot = name.lastIndexOf('.');
  final suffix = dot > 0 && name.length - dot <= 16 ? name.substring(dot) : '';
  final base = suffix.isEmpty ? name : name.substring(0, dot);
  var capacity = 240 - utf8.encode(suffix).length;
  final result = StringBuffer();
  for (final rune in base.runes) {
    capacity -= rune < 0x80
        ? 1
        : rune < 0x800
        ? 2
        : rune < 0x10000
        ? 3
        : 4;
    if (capacity < 0) break;
    result.writeCharCode(rune);
  }
  return '${result.toString().trimRight()}$suffix';
}
