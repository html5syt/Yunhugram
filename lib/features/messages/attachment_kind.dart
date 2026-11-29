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

  Uri? resolve(String? key) {
    if (key == null || key.trim().isEmpty || key.length > 4096) return null;
    final uri = Uri.tryParse(key);
    if (uri == null) return null;
    if (uri.hasScheme || uri.hasAuthority) {
      return uri.scheme == 'https' &&
              uri.host == host &&
              uri.userInfo.isEmpty &&
              uri.port == 443 &&
              !uri.hasFragment
          ? uri
          : null;
    }
    if (uri.hasQuery ||
        uri.hasFragment ||
        uri.path.startsWith('/') ||
        uri.pathSegments.any((segment) => segment == '.' || segment == '..')) {
      return null;
    }
    return Uri(scheme: 'https', host: host, pathSegments: uri.pathSegments);
  }
}

typedef ChatMedia = ({
  ChatAttachmentKind kind,
  Uri? uri,
  String name,
  int seconds,
});
