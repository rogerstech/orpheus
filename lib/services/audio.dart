import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

enum LoopMode { off, all, one }

/// The music player: one queue, gapless, shared by every screen.
///
/// mpv owns the real playlist; [queue] mirrors it (rebuilt from mpv's list on every change, so
/// adds, moves and shuffles can never drift apart). Shuffle is done here, not with mpv's
/// playlist-shuffle: the playing song moves to the top and only the songs after it are mixed,
/// and turning shuffle off puts the original order back without interrupting the song.
class AudioController extends ChangeNotifier {
  AudioController._() {
    player.stream.playlist.listen(_onPlaylist);
    player.stream.playing.listen((_) => notifyListeners());
    _configure();
  }
  static final instance = AudioController._();

  final Player player = Player(configuration: const PlayerConfiguration(title: 'Orpheus', vo: 'null'));
  List<MediaItem> queue = [];
  int index = -1;
  TrackInfo info = const TrackInfo();
  LoopMode repeat = LoopMode.off;
  bool shuffle = false;

  final _byUri = <String, MediaItem>{};
  List<String> _original = [];        // queue order before shuffling (uris)
  String? _currentKey;
  final _rng = Random();

  bool get active => index >= 0 && index < queue.length;

  /// The queue in its unshuffled order (what "Save as playlist" keeps): shuffle is a way of
  /// playing a list, not part of it.
  List<MediaItem> get unshuffledQueue {
    if (!shuffle || _original.isEmpty) return List.of(queue);
    final inQueue = {for (final q in queue) q.key};
    final ordered = [for (final u in _original) if (_byUri[u] != null && inQueue.contains(_byUri[u]!.key)) _byUri[u]!];
    final seen = {for (final o in ordered) o.key};
    return [...ordered, ...queue.where((q) => !seen.contains(q.key))];
  }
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
    final prefs = await SharedPreferences.getInstance();
    repeat = LoopMode.values[(prefs.getInt('audio.repeat') ?? 0).clamp(0, 2)];
    shuffle = prefs.getBool('audio.shuffle') ?? false;
    await player.setPlaylistMode(_mode(repeat));
    notifyListeners();
  }

  static PlaylistMode _mode(LoopMode r) =>
      switch (r) { LoopMode.off => PlaylistMode.none, LoopMode.all => PlaylistMode.loop, LoopMode.one => PlaylistMode.single };

  Media _media(MediaItem item) {
    final m = Media(StreamServer.instance.urlFor(item));
    _byUri[m.uri] = item;
    return m;
  }

  List<String> get _uris => [for (final m in player.state.playlist.medias) m.uri];

  /// Plays [items] starting at [start]; the rest of the list follows gaplessly.
  /// With shuffle on, [start] plays first and the others follow in random order.
  Future<void> playQueue(List<MediaItem> items, int start) async {
    final medias = [for (final i in items) _media(i)];
    _original = [for (final m in medias) m.uri];
    var order = List.of(medias);
    var at = start;
    if (shuffle && order.length > 1) {
      final first = order.removeAt(start);
      order.shuffle(_rng);
      order = [first, ...order];
      at = 0;
    }
    queue = [for (final m in order) _byUri[m.uri]!];
    index = at;
    info = TrackInfo(title: queue[at].title);
    notifyListeners();
    await player.open(Playlist(order, index: at));
  }

  /// Adds songs right after the one playing ("Play next") or at the end ("Add to queue").
  /// With nothing playing, they simply start playing.
  Future<void> enqueue(List<MediaItem> items, {bool next = false}) async {
    if (items.isEmpty) return;
    if (!active) return playQueue(items, 0);
    await _edit(() async {
      var at = index + 1;
      final curOrig = _original.indexOf(_uris[index]);
      var origAt = curOrig < 0 ? _original.length : curOrig + 1;
      for (final item in items) {
        final m = _media(item);
        await player.add(m);
        if (next) {
          final last = player.state.playlist.medias.length - 1;
          if (last != at) await player.move(last, at);
          _original.insert(origAt++, m.uri);     // the unshuffled order gets it next too
          at++;
        } else {
          _original.add(m.uri);
        }
      }
    });
  }

  /// Takes a song out of the queue (not the one playing).
  Future<void> removeAt(int i) async {
    if (i == index || i < 0 || i >= queue.length) return;
    final uri = _uris[i];
    await _edit(() => player.remove(i));
    final o = _original.indexOf(uri);
    if (o >= 0) _original.removeAt(o);
  }

  Future<void> cycleRepeat() async {
    repeat = LoopMode.values[(repeat.index + 1) % LoopMode.values.length];
    notifyListeners();
    await player.setPlaylistMode(_mode(repeat));
    (await SharedPreferences.getInstance()).setInt('audio.repeat', repeat.index);
  }

  Future<void> toggleShuffle() async {
    shuffle = !shuffle;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool('audio.shuffle', shuffle);
    if (!active || queue.length < 2) return;
    final uris = _uris;
    final cur = uris[index];
    List<String> target;
    if (shuffle) {
      final rest = List.of(uris)..removeAt(index);
      rest.shuffle(_rng);
      target = [cur, ...rest];
    } else {
      target = [..._original.where(uris.contains), ...uris.where((u) => !_original.contains(u))];
    }
    await _edit(() async {
      // move mpv's playlist into [target] order without stopping the song
      final work = _uris;
      for (var t = 0; t < target.length && t < work.length; t++) {
        final p = work.indexOf(target[t], t);
        if (p > t) {
          await player.move(p, t);
          work.insert(t, work.removeAt(p));
        }
      }
    });
  }

  // ---- keeping [queue]/[index] in step with mpv -------------------------------------------
  // While we add/move, media_kit publishes the new list before mpv has confirmed where the playing
  // song ended up, so its index can point at a neighbour for a moment. Edits run under _edit():
  // events are ignored meanwhile, and right after an edit the index is read from mpv itself.

  int _editing = 0;
  DateTime _editedAt = DateTime(2000);
  bool get _recentlyEdited => DateTime.now().difference(_editedAt) < const Duration(seconds: 2);

  Future<void> _edit(Future<void> Function() body) async {
    _editing++;
    try {
      await body();
    } finally {
      _editing--;
      _editedAt = DateTime.now();
    }
    final pl = player.state.playlist;
    queue = [for (final m in pl.medias) _byUri[m.uri] ?? MediaItem(path: m.uri)];
    final i = _currentKey == null ? -1 : queue.indexWhere((q) => q.key == _currentKey);
    index = i >= 0 ? i : pl.index;
    notifyListeners();
    await _confirmIndex();
  }

  void _onPlaylist(Playlist pl) {
    if (_editing > 0) return;
    queue = [for (final m in pl.medias) _byUri[m.uri] ?? MediaItem(path: m.uri)];
    if (_recentlyEdited) {
      _confirmIndex();
      notifyListeners();
      return;
    }
    index = pl.index;
    _checkTrack();
  }

  /// Reads the playing position straight from mpv.
  Future<void> _confirmIndex() async {
    final native = player.platform;
    if (native is! NativePlayer) return;
    try {
      final v = int.tryParse((await native.getProperty('playlist-playing-pos')).trim());
      if (v != null && v >= 0 && v < queue.length && v != index) {
        index = v;
        _checkTrack();
      }
    } catch (_) {}
  }

  void _checkTrack() {
    final key = active ? current!.key : null;
    if (key != _currentKey) {
      _currentKey = key;
      _onTrackChange();
    } else {
      notifyListeners();
    }
  }

  Future<void> _onTrackChange() async {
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
    _original = [];
    _currentKey = null;
    notifyListeners();
  }

  Future<void> pause() async {
    if (player.state.playing) await player.pause();
  }
}
