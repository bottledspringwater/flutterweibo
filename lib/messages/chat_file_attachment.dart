import '../feed/feed_data.dart';
import '../reading/media_cache.dart';

enum ChatAttachmentKind { voice, video, file }

class ChatFileAttachment {
  const ChatFileAttachment(
      {required this.url,
      required this.name,
      required this.extension,
      required this.kind,
      this.mime,
      this.bytes,
      this.seconds});
  final String url, name, extension;
  final ChatAttachmentKind kind;
  final int? bytes, seconds;
  final String? mime;
  static final _pathSeparator = RegExp(r'[/\\]');
  static final _controlChars = RegExp(r'[\x00-\x1f\x7f]');
  static final _extensionPattern = RegExp(r'^[a-z0-9]{1,12}$');
  static ChatFileAttachment? parse(Object? value) {
    final data = asMap(value);
    final url = webUrl(data['url']);
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || !MediaCache.allowed(uri)) return null;
    final name = '${data['filename'] ?? ''}'
        .split(_pathSeparator)
        .last
        .replaceAll(_controlChars, '')
        .trim();
    final mimeValue = data['mime_type'] ?? data['mime'] ?? data['content_type'];
    final mime = mimeValue is String
        ? mimeValue.split(';').first.trim().toLowerCase()
        : '';
    final rawExtension =
        '${data['extension'] ?? (name.contains('.') ? name.split('.').last : '')}'
            .trim()
            .toLowerCase();
    final detectedExtension = switch (mime) {
      'audio/mp4' || 'audio/x-m4a' => 'm4a',
      'audio/mpeg' => 'mp3',
      'audio/amr' => 'amr',
      'audio/aac' => 'aac',
      'audio/wav' || 'audio/x-wav' => 'wav',
      'audio/ogg' => 'ogg',
      'video/mp4' => 'mp4',
      'video/quicktime' => 'mov',
      'video/webm' => 'webm',
      _ => null,
    };
    final extension = detectedExtension ??
        (_extensionPattern.hasMatch(rawExtension) ? rawExtension : 'bin');
    final kind = switch (mime.split('/').first) {
      'audio' => ChatAttachmentKind.voice,
      'video' => ChatAttachmentKind.video,
      _ => switch (extension) {
          'amr' ||
          'aac' ||
          'm4a' ||
          'mp3' ||
          'wav' ||
          'ogg' =>
            ChatAttachmentKind.voice,
          'mp4' || 'mov' || 'webm' || 'm4v' => ChatAttachmentKind.video,
          _ => ChatAttachmentKind.file,
        },
    };
    final seconds = integer(data['soundtime'] ?? data['duration']);
    return ChatFileAttachment(
      url: url!,
      name: name,
      extension: extension,
      mime:
          mime.startsWith('audio/') || mime.startsWith('video/') ? mime : null,
      kind: kind,
      bytes: integer(data['filesize']),
      seconds:
          seconds != null && seconds > 0 && seconds <= 86400 ? seconds : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        'filename': name,
        'extension': extension,
        if (mime != null) 'mime_type': mime,
        'filesize': bytes,
        'soundtime': seconds
      };
}
