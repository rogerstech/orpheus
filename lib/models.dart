import 'package:path/path.dart' as p;

/// A NAS share Orpheus can browse. The password is kept in secure storage, not here.
class NasSource {
  final String id;
  final String name;
  final String host;
  final String share;
  final String user;
  final String domain;

  const NasSource({
    required this.id,
    required this.name,
    required this.host,
    required this.share,
    this.user = '',
    this.domain = '',
  });

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'host': host, 'share': share, 'user': user, 'domain': domain};

  factory NasSource.fromJson(Map<String, dynamic> j) => NasSource(
        id: j['id'] as String,
        name: j['name'] as String,
        host: j['host'] as String,
        share: j['share'] as String,
        user: (j['user'] ?? '') as String,
        domain: (j['domain'] ?? '') as String,
      );
}

enum MediaKind { video, audio, subtitle, image, other }

const _video = {
  'mkv', 'mp4', 'm4v', 'avi', 'mov', 'wmv', 'webm', 'flv', 'mpg', 'mpeg', 'ts', 'm2ts', 'mts',
  'vob', '3gp', 'ogv', 'divx', 'rmvb', 'rm', 'asf', 'f4v', 'mxf', 'iso',
};
const _audio = {
  'mp3', 'flac', 'm4a', 'aac', 'ogg', 'oga', 'opus', 'wav', 'wma', 'alac', 'aiff', 'aif', 'ape',
  'wv', 'mka', 'dsf', 'dff', 'mpc', 'ac3', 'dts', 'mid', 'midi', 'xm', 'mod', 's3m', 'it', 'tta',
};
const _subs = {'srt', 'ass', 'ssa', 'vtt', 'sub', 'idx', 'sup'};
const _images = {'jpg', 'jpeg', 'png', 'webp'};

/// Types Orpheus registers itself for with Windows / macOS ("Open with" and default player).
/// Left out on purpose: .iso (disk images should still mount) and .ts (also TypeScript source).
final Set<String> associatedVideo = _video.difference({'iso', 'ts'});
final Set<String> associatedAudio = Set.of(_audio);

MediaKind kindOf(String name) {
  final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
  if (_video.contains(ext)) return MediaKind.video;
  if (_audio.contains(ext)) return MediaKind.audio;
  if (_subs.contains(ext)) return MediaKind.subtitle;
  if (_images.contains(ext)) return MediaKind.image;
  return MediaKind.other;
}

/// One playable file, from a NAS share or the local disk.
class MediaItem {
  /// For NAS files: the source id. For local files: null.
  final String? sourceId;

  /// Share-relative path (NAS) or absolute path (local).
  final String path;

  const MediaItem({this.sourceId, required this.path});

  bool get isLocal => sourceId == null;
  String get name => p.basename(path);
  String get title => p.basenameWithoutExtension(path);
  MediaKind get kind => kindOf(path);

  /// Stable key for remembering playback position.
  String get key => '${sourceId ?? 'local'}:$path';
}
