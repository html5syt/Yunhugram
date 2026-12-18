const maxChatAttachmentBytes = 40 * 1024 * 1024;
typedef ChatAttachment = ({
  ChatAttachmentKind kind,
  String path,
  int? duration,
});

/// 云湖附件类别及默认 HTTPS 分发地址。
enum ChatAttachmentKind {
  image('attachmentPhoto', 'msg_gallery', 'chat-img.jwznb.com'),
  video('attachmentVideo', 'msg_video', 'chat-video1.jwznb.com'),
  file('attachmentFile', 'msg_input_attach2', 'chat-file.jwznb.com'),
  audio('groupVoiceMessages', 'input_mic', 'chat-audio1.jwznb.com');

  const ChatAttachmentKind(this.label, this.icon, this.host);
  final String label, icon, host;

  bool allows(Uri uri) =>
      validChatMediaUri(uri) &&
      switch (this) {
        ChatAttachmentKind.image => _imageHosts.contains(uri.host),
        ChatAttachmentKind.file => _fileHosts.contains(uri.host),
        ChatAttachmentKind.video => _videoHosts.contains(uri.host),
        ChatAttachmentKind.audio => _audioHosts.contains(uri.host),
      };

  Uri? resolve(String? key) {
    if (key == null) return null;
    final trimmed = key.trim();
    if (trimmed.isEmpty || trimmed.length > 8192) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    if (uri.hasScheme || uri.hasAuthority) {
      final candidate = uri.scheme == 'http' && !uri.hasPort
          ? uri.replace(scheme: 'https')
          : uri;
      return allows(candidate) ? candidate : null;
    }
    if (uri.hasFragment || trimmed.startsWith('//')) {
      return null;
    }
    final normalizedPath = uri.path.startsWith('/')
        ? uri.path.substring(1)
        : uri.path;
    final segments = Uri(path: normalizedPath).pathSegments;
    if (segments.isEmpty ||
        segments.any((part) => part == '.' || part == '..')) {
      return null;
    }
    return Uri(
      scheme: 'https',
      host: host,
      pathSegments: segments,
      query: uri.hasQuery ? uri.query : null,
    );
  }
}

const _imageHosts = {
  'chat-img.jwznb.com',
  'chat-img1.jwznb.com',
  'chat-img2.jwznb.com',
  'chat-img3.jwznb.com',
};
const _fileHosts = {
  'chat-file.jwznb.com',
  'chat-file1.jwznb.com',
  'chat-file-oss.jwznb.com',
  'chat-storage1.jwznb.com',
};
const _videoOnlyHosts = {
  'chat-video1.jwznb.com',
  'chat-video.jwznb.com',
  'chat-video2.jwznb.com',
  'chat-video-oss.jwznb.com',
};
const _audioOnlyHosts = {
  'chat-audio1.jwznb.com',
  'chat-audio.jwznb.com',
  'chat-audio2.jwznb.com',
  'chat-audio3.jwznb.com',
  'chat-audio-oss.jwznb.com',
};
const _videoHosts = {..._videoOnlyHosts, ..._fileHosts};
const _audioHosts = {..._audioOnlyHosts, ..._fileHosts};
const _chatMediaHosts = {
  ..._imageHosts,
  ..._fileHosts,
  ..._videoOnlyHosts,
  ..._audioOnlyHosts,
};

/// CDN 跳转也只接受云湖的 HTTPS 文件服务。
bool validChatMediaUri(Uri uri) =>
    uri.scheme == 'https' &&
    _chatMediaHosts.contains(uri.host) &&
    uri.userInfo.isEmpty &&
    uri.port == 443 &&
    !uri.authority.contains('@') &&
    !uri.hasFragment &&
    uri.pathSegments.isNotEmpty;

const chatMediaHeaders = {'Referer': 'http://myapp.jwznb.com'};

typedef ChatMedia = ({
  ChatAttachmentKind kind,
  Uri? uri,
  String name,
  int seconds,
  int bytes,
  double? aspect,
});

/// 聊天气泡和预览页共用文件大小格式。
String chatMediaSize(int bytes) {
  var size = bytes.toDouble(), i = 0;
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  while (size >= 1024 && i < units.length - 1) {
    size /= 1024;
    i++;
  }
  return '${size.toStringAsFixed(i == 0 || size >= 10 ? 0 : 1)} ${units[i]}';
}
