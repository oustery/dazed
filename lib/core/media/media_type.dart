/// Определение типа медиа по mime или расширению.
/// Кодеки устройства проверяются плеером; здесь только маршрутизация.
enum MediaKind { image, video, audio, other }

class MediaTypeDetector {
  const MediaTypeDetector();

  static const Set<String> _imageMime = {
    'image/jpeg',
    'image/png',
    'image/gif',
    'image/webp',
    'image/bmp',
    'image/heic',
    'image/heif',
    'image/avif',
  };
  static const Set<String> _videoMime = {
    'video/mp4',
    'video/webm',
    'video/x-matroska',
    'video/quicktime',
    'video/x-msvideo',
    'video/3gpp',
    'video/mpeg',
    'video/mp2t',
  };

  static const List<String> _imageExt = [
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
    '.bmp',
    '.heic',
    '.heif',
    '.avif',
  ];
  static const List<String> _videoExt = [
    '.mp4',
    '.mkv',
    '.webm',
    '.mov',
    '.avi',
    '.m4v',
    '.3gp',
    '.mpg',
    '.mpeg',
    '.ts',
    '.wmv',
  ];

  MediaKind detect({String? mimeType, required String fileName}) {
    final mime = mimeType?.toLowerCase();
    if (mime != null) {
      if (_imageMime.contains(mime)) return MediaKind.image;
      if (_videoMime.contains(mime)) return MediaKind.video;
      if (mime.startsWith('image/')) return MediaKind.image;
      if (mime.startsWith('video/')) return MediaKind.video;
      if (mime.startsWith('audio/')) return MediaKind.audio;
    }
    final lower = fileName.toLowerCase();
    if (_imageExt.any(lower.endsWith)) return MediaKind.image;
    if (_videoExt.any(lower.endsWith)) return MediaKind.video;
    if (lower.endsWith('.mp3') ||
        lower.endsWith('.flac') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.ogg')) {
      return MediaKind.audio;
    }
    return MediaKind.other;
  }
}
