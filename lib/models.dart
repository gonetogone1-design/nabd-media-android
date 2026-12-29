import 'dart:convert';

class AppSettings {
  String defaultMode; // video | audio
  String defaultQuality; // best | 2160 | 1440 | 1080 | 720 | 480 | 360
  String videoContainer; // mp4 | mkv | webm
  String audioFormat; // mp3 | m4a | opus | wav
  String audioBitrate; // 320 | 256 | 192 | 128
  bool embedMetadata;
  bool embedThumbnail;
  bool embedSubtitles;
  String subtitleLangs;
  String proxy;
  String filenameTemplate;

  AppSettings({
    this.defaultMode = 'video',
    this.defaultQuality = '1080',
    this.videoContainer = 'mp4',
    this.audioFormat = 'mp3',
    this.audioBitrate = '320',
    this.embedMetadata = true,
    this.embedThumbnail = true,
    this.embedSubtitles = false,
    this.subtitleLangs = 'ar,en',
    this.proxy = '',
    this.filenameTemplate = '%(title).100B [%(id)s].%(ext)s',
  });

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        defaultMode: (json['defaultMode'] as String?) ?? 'video',
        defaultQuality: (json['defaultQuality'] as String?) ?? '1080',
        videoContainer: (json['videoContainer'] as String?) ?? 'mp4',
        audioFormat: (json['audioFormat'] as String?) ?? 'mp3',
        audioBitrate: (json['audioBitrate'] as String?) ?? '320',
        embedMetadata: (json['embedMetadata'] as bool?) ?? true,
        embedThumbnail: (json['embedThumbnail'] as bool?) ?? true,
        embedSubtitles: (json['embedSubtitles'] as bool?) ?? false,
        subtitleLangs: (json['subtitleLangs'] as String?) ?? 'ar,en',
        proxy: (json['proxy'] as String?) ?? '',
        filenameTemplate: (json['filenameTemplate'] as String?) ??
            '%(title).100B [%(id)s].%(ext)s',
      );

  Map<String, dynamic> toJson() => {
        'defaultMode': defaultMode,
        'defaultQuality': defaultQuality,
        'videoContainer': videoContainer,
        'audioFormat': audioFormat,
        'audioBitrate': audioBitrate,
        'embedMetadata': embedMetadata,
        'embedThumbnail': embedThumbnail,
        'embedSubtitles': embedSubtitles,
        'subtitleLangs': subtitleLangs,
        'proxy': proxy,
        'filenameTemplate': filenameTemplate,
      };
}

class MediaQuality {
  final int height;
  final String label;
  final int filesize;

  const MediaQuality({
    required this.height,
    required this.label,
    required this.filesize,
  });

  factory MediaQuality.fromJson(Map<String, dynamic> json) => MediaQuality(
        height: (json['height'] as num?)?.toInt() ?? 1080,
        label: (json['label'] as String?) ?? '1080p',
        filesize: (json['filesize'] as num?)?.toInt() ?? 0,
      );
}

class PlaylistEntry {
  final String title;
  final int duration;

  const PlaylistEntry({required this.title, required this.duration});

  factory PlaylistEntry.fromJson(Map<String, dynamic> json) => PlaylistEntry(
        title: (json['title'] as String?) ?? 'مقطع',
        duration: (json['duration'] as num?)?.toInt() ?? 0,
      );
}

class MediaPreview {
  final String url;
  final String platform;
  final bool isPlaylist;
  final String title;
  final String uploader;
  final String thumbnail;
  final int duration;
  final int viewCount;
  final int playlistCount;
  final bool hasFfmpeg;
  final List<MediaQuality> qualities;
  final List<PlaylistEntry> entries;

  const MediaPreview({
    required this.url,
    required this.platform,
    required this.isPlaylist,
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.duration,
    required this.viewCount,
    required this.playlistCount,
    required this.hasFfmpeg,
    required this.qualities,
    required this.entries,
  });

  factory MediaPreview.fromRawJson(String raw) {
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final rawQualities = (json['qualities'] as List?) ?? const [];
    final rawEntries = (json['entries'] as List?) ?? const [];
    return MediaPreview(
      url: (json['url'] as String?) ?? '',
      platform: (json['platform'] as String?) ?? 'ويب',
      isPlaylist: (json['isPlaylist'] as bool?) ?? false,
      title: (json['title'] as String?) ?? 'بدون عنوان',
      uploader: (json['uploader'] as String?) ?? '',
      thumbnail: (json['thumbnail'] as String?) ?? '',
      duration: (json['duration'] as num?)?.toInt() ?? 0,
      viewCount: (json['viewCount'] as num?)?.toInt() ?? 0,
      playlistCount: (json['playlistCount'] as num?)?.toInt() ?? 1,
      hasFfmpeg: (json['hasFfmpeg'] as bool?) ?? false,
      qualities: rawQualities
          .whereType<Map>()
          .map((e) => MediaQuality.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      entries: rawEntries
          .whereType<Map>()
          .map((e) => PlaylistEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class DownloadTask {
  final String id;
  final String url;
  final String title;
  final String uploader;
  final String thumbnail;
  final String platform;
  final int duration;
  final String mode;
  final String quality;
  final String container;
  final String audioBitrate;
  final bool embedSubtitles;
  final bool isPlaylist;
  String status; // queued | downloading | processing | completed | error | cancelled
  double progress;
  int eta;
  String line;
  String uri;
  String filename;
  int totalBytes;

  DownloadTask({
    required this.id,
    required this.url,
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.platform,
    required this.duration,
    required this.mode,
    required this.quality,
    required this.container,
    required this.audioBitrate,
    required this.embedSubtitles,
    required this.isPlaylist,
    this.status = 'queued',
    this.progress = 0.0,
    this.eta = -1,
    this.line = 'جاري التجهيز...',
    this.uri = '',
    this.filename = '',
    this.totalBytes = 0,
  });

  bool get isActive =>
      status == 'queued' || status == 'downloading' || status == 'processing';
}

class HistoryItem {
  final String id;
  final String url;
  final String title;
  final String uploader;
  final String thumbnail;
  final String platform;
  final int duration;
  final String mode;
  final String quality;
  final String container;
  final String filename;
  final String uri;
  final String mime;
  final int filesize;
  final int completedAt;

  const HistoryItem({
    required this.id,
    required this.url,
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.platform,
    required this.duration,
    required this.mode,
    required this.quality,
    required this.container,
    required this.filename,
    required this.uri,
    required this.mime,
    required this.filesize,
    required this.completedAt,
  });

  factory HistoryItem.fromMap(Map<dynamic, dynamic> map) => HistoryItem(
        id: (map['id'] as String?) ?? '',
        url: (map['url'] as String?) ?? '',
        title: (map['title'] as String?) ?? 'بدون عنوان',
        uploader: (map['uploader'] as String?) ?? '',
        thumbnail: (map['thumbnail'] as String?) ?? '',
        platform: (map['platform'] as String?) ?? 'ويب',
        duration: (map['duration'] as num?)?.toInt() ?? 0,
        mode: (map['mode'] as String?) ?? 'video',
        quality: (map['quality'] as String?) ?? '',
        container: (map['container'] as String?) ?? 'mp4',
        filename: (map['filename'] as String?) ?? '',
        uri: (map['uri'] as String?) ?? '',
        mime: (map['mime'] as String?) ?? '*/*',
        filesize: (map['filesize'] as num?)?.toInt() ?? 0,
        completedAt: (map['completedAt'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'title': title,
        'uploader': uploader,
        'thumbnail': thumbnail,
        'platform': platform,
        'duration': duration,
        'mode': mode,
        'quality': quality,
        'container': container,
        'filename': filename,
        'uri': uri,
        'mime': mime,
        'filesize': filesize,
        'completedAt': completedAt,
      };
}

class EngineStatus {
  final bool ytDlpReady;
  final String ytDlpVersion;
  final bool ffmpegReady;
  final bool cookiesExists;
  final String downloadsPath;
  final int downloadsCount;
  final int downloadsSize;

  const EngineStatus({
    this.ytDlpReady = false,
    this.ytDlpVersion = '—',
    this.ffmpegReady = false,
    this.cookiesExists = false,
    this.downloadsPath = 'Downloads/NabdMedia',
    this.downloadsCount = 0,
    this.downloadsSize = 0,
  });

  factory EngineStatus.fromMap(Map<dynamic, dynamic> map) => EngineStatus(
        ytDlpReady: (map['ytDlpReady'] as bool?) ?? false,
        ytDlpVersion: (map['ytDlpVersion'] as String?) ?? '—',
        ffmpegReady: (map['ffmpegReady'] as bool?) ?? false,
        cookiesExists: (map['cookiesExists'] as bool?) ?? false,
        downloadsPath: (map['downloadsPath'] as String?) ?? 'Downloads/NabdMedia',
        downloadsCount: (map['downloadsCount'] as num?)?.toInt() ?? 0,
        downloadsSize: (map['downloadsSize'] as num?)?.toInt() ?? 0,
      );
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var idx = 0;
  while (value >= 1024 && idx < units.length - 1) {
    value /= 1024;
    idx++;
  }
  final decimals = value >= 100 ? 0 : (value >= 10 ? 1 : 2);
  return '${value.toStringAsFixed(decimals)} ${units[idx]}';
}

String formatDuration(int seconds) {
  if (seconds <= 0) return '';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  if (h > 0) return '$h:${two(m)}:${two(s)}';
  return '$m:${two(s)}';
}

String formatEta(int seconds) {
  if (seconds < 0) return '—';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  if (h > 0) return '$h:${two(m)}:${two(s)}';
  return '${two(m)}:${two(s)}';
}

String formatViews(int count) {
  if (count <= 0) return '';
  if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1)}M مشاهدة';
  if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K مشاهدة';
  return '$count مشاهدة';
}

String formatShortDate(int millis) {
  if (millis <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

String? detectPlatformLabel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final candidate = trimmed.startsWith('http') ? trimmed : 'https://$trimmed';
  final uri = Uri.tryParse(candidate);
  if (uri == null || uri.host.isEmpty || !uri.host.contains('.')) return null;
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  const map = <String, List<String>>{
    'YouTube': ['youtube.com', 'youtu.be', 'music.youtube.com'],
    'TikTok': ['tiktok.com', 'vm.tiktok.com', 'vt.tiktok.com'],
    'Instagram': ['instagram.com', 'instagr.am'],
    'X (Twitter)': ['twitter.com', 'x.com', 'fxtwitter.com', 'vxtwitter.com'],
    'Facebook': ['facebook.com', 'fb.watch', 'fb.com'],
    'Reddit': ['reddit.com', 'redd.it', 'v.redd.it'],
    'Twitch': ['twitch.tv', 'clips.twitch.tv'],
    'Vimeo': ['vimeo.com'],
    'SoundCloud': ['soundcloud.com', 'on.soundcloud.com'],
    'Pinterest': ['pinterest.com', 'pin.it'],
    'Telegram': ['t.me', 'telegram.me'],
    'Dailymotion': ['dailymotion.com', 'dai.ly'],
    'Threads': ['threads.net', 'threads.com'],
  };
  for (final entry in map.entries) {
    if (entry.value.any((d) => host == d || host.endsWith('.$d'))) {
      return entry.key;
    }
  }
  return host;
}
