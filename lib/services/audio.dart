import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../models.dart';
import 'smb_hub.dart';
import 'stream_server.dart';

/// Song details read from the file's tags by mpv.
class TrackInfo {
  final String title;
  final String artist;
  final String album;
  const TrackInfo({this.title = '', this.artist = '', this.album = ''});
}

/// The music player: one queue, gapless, shared by every screen.
class AudioController extends ChangeNotifier {
  AudioController._() {
    player.stream.playlist.listen((_) => _onTrackChange());
    player.stream.playing.listen((_) => notifyListeners());
    _configure();
  }
  static final instance = AudioController._();

  final Player player = Player(configuration: const PlayerConfiguration(title: 'Orpheus', vo: 'null'));
  List<MediaItem> queue = [];
  int index = -1;
  TrackInfo info = const TrackInfo();

  bool get active => index >= 0 && index < queue.length;
  MediaItem? get current => active ? queue[index] : null;

  Future<void> _configure() async {
    final native = player.platform;
    if (native is NativePlayer) {
      await native.setProperty('gapless-audio', 'yes');
      await native.setProperty('prefetch-playlist', 'yes');
      await native.setProperty('cache', 'yes');
      await native.setProperty('demuxer-max-bytes', '64MiB');
      await native.setProperty('audio-display', 'no'); // never decode cover art as video
    }
  }

  /// Plays [items] starting at [start]; the rest of the list follows gaplessly.
  Future<void> playQueue(List<MediaItem> items, int start) async {
    queue = List.of(items);
    index = start;
    info = TrackInfo(title: items[start].title);
    notifyListeners();
    await player.open(
      Playlist([for (final i in items) Media(StreamServer.instance.urlFor(i))], index: start),
    );
  }

  Future<void> _onTrackChange() async {
    index = player.state.playlist.index;
    info = TrackInfo(title: current?.title ?? '');
    notifyListeners();
    // Tags arrive a moment after the file opens.
    for (var tries = 0; tries < 10 && active; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final t = await _readTags();
      if (t != null) {
        info = t;
        notifyListeners();
        return;
      }
    }
  }

  Future<TrackInfo?> _readTags() async {
    final native = player.platform;
    if (native is! NativePlayer) return null;
    Future<String> prop(String name) async {
      try {
        return (await native.getProperty(name)).trim();
      } catch (_) {
        return '';
      }
    }

    final title = await prop('metadata/by-key/Title');
    final artist = await prop('metadata/by-key/Artist');
    final album = await prop('metadata/by-key/Album');
    if (title.isEmpty && artist.isEmpty && album.isEmpty) return null;
    return TrackInfo(title: title.isEmpty ? (current?.title ?? '') : title, artist: artist, album: album);
  }

  /// Cover art URL: the first cover.jpg / folder.jpg style image in the song's folder.
  final _coverCache = <String, String?>{};
  Future<String?> coverFor(MediaItem item) async {
    if (item.isLocal) return null;
    final dir = item.path.contains('/') ? item.path.substring(0, item.path.lastIndexOf('/')) : '';
    final key = '${item.sourceId}:$dir';
    if (_coverCache.containsKey(key)) return _coverCache[key];
    String? url;
    try {
      final entries = await SmbHub.instance.list(item.sourceId!, dir);
      const preferred = ['cover', 'folder', 'front', 'album', 'albumart'];
      final images = entries.where((e) => !e.isDirectory && kindOf(e.name) == MediaKind.image).toList();
      images.sort((a, b) {
        int rank(String n) {
          final base = n.toLowerCase().split('.').first;
          final i = preferred.indexOf(base);
          return i < 0 ? 99 : i;
        }
        return rank(a.name).compareTo(rank(b.name));
      });
      if (images.isNotEmpty) {
        url = StreamServer.instance.urlForPath(item.sourceId!, SmbHub.join(dir, images.first.name));
      }
    } catch (_) {}
    return _coverCache[key] = url;
  }

  Future<void> toggle() => player.playOrPause();
  Future<void> next() => player.next();
  Future<void> previous() async {
    // Like most players: restart the song unless we're in its first few seconds.
    if (player.state.position > const Duration(seconds: 4)) {
      await player.seek(Duration.zero);
    } else {
      await player.previous();
    }
  }

  Future<void> stop() async {
    await player.stop();
    queue = [];
    index = -1;
    notifyListeners();
  }

  Future<void> pause() async {
    if (player.state.playing) await player.pause();
  }
}
