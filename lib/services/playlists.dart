import 'dart:async';
import 'dart:convert';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import 'nas_path.dart';
import 'smb_hub.dart';
import 'sources.dart';

/// A saved list of songs, in play order. Deleted playlists are kept as "tombstones" for a while
/// so the delete reaches the other devices.
class SavedPlaylist {
  final String id;
  String name;
  List<MediaItem> items;
  DateTime updated;
  bool deleted;

  SavedPlaylist({required this.id, required this.name, required this.items, DateTime? updated, this.deleted = false})
      : updated = updated ?? DateTime.now();
}

/// Playlists, shared by every device through one file on a NAS share
/// (`Orpheus/playlists.json`), with a copy on the device for offline use.
///
/// Songs are stored by NAS host + share + path, not by this device's source id, so the same
/// playlist plays on every device that has that share added. Merging: per playlist, the newest
/// change wins (a delete is a change too).
class PlaylistStore extends ChangeNotifier {
  PlaylistStore._();
  static final instance = PlaylistStore._();

  static const _key = 'playlists.v2';
  static const _oldKey = 'playlists.v1';
  static const _storageKey = 'playlists.storage'; // source id, '' = this device only, missing = automatic
  static const nasDir = 'Orpheus';
  static const nasFile = 'Orpheus/playlists.json';
  static const _keepTombstones = Duration(days: 180);

  List<SavedPlaylist> _lists = [];
  String? _storage;
  bool syncing = false;
  String? syncError;
  DateTime? lastSync;
  bool _again = false;

  /// Most recently changed first; deleted ones left out.
  List<SavedPlaylist> get playlists =>
      _lists.where((l) => !l.deleted).toList()..sort((a, b) => b.updated.compareTo(a.updated));

  // ---- where playlists live ----------------------------------------------------------------

  /// The NAS source holding the shared file, or null for "this device only".
  /// Automatic (never chosen): the first NAS share.
  String? get storageSourceId {
    if (_storage == '') return null;
    if (_storage != null && SourceStore.instance.byId(_storage!) != null) return _storage;
    final all = SourceStore.instance.sources;
    return all.isEmpty ? null : all.first.id;
  }

  Future<void> setStorage(String? sourceId) async {
    _storage = sourceId ?? '';
    (await SharedPreferences.getInstance()).setString(_storageKey, _storage!);
    syncError = null;
    notifyListeners();
    await sync();
  }

  // ---- item <-> stored form -----------------------------------------------------------------

  static Map<String, dynamic> refOf(MediaItem i) {
    if (i.sourceId == null) {
      // a file on a mapped drive / mount: always saved as NAS host + share + path
      final r = NasPath.resolve(i.path);
      return r == null ? {'l': i.path} : {'h': r.host, 'sh': r.share, 'p': r.path};
    }
    if (i.sourceId!.startsWith('nas|')) {
      final p = i.sourceId!.split('|');
      return {'h': p[1], 'sh': p[2], 'p': i.path};
    }
    final s = SourceStore.instance.byId(i.sourceId!);
    if (s == null) return {'id': i.sourceId, 'p': i.path};
    return {'h': s.host, 'sh': s.share, 'p': i.path};
  }

  /// A share this device hasn't added keeps a placeholder id ("nas|host|share"), so the song
  /// stays in the playlist (and on the NAS) and plays once that share is added here.
  static MediaItem itemOf(Map<String, dynamic> r) {
    if (r['l'] != null) {
      // saved by an older version as this device's own path: use the NAS form if it is on one
      final n = NasPath.resolve(r['l'] as String);
      if (n == null) return MediaItem(path: r['l'] as String);
      r = {'h': n.host, 'sh': n.share, 'p': n.path};
    }
    final path = (r['p'] ?? '') as String;
    if (r['h'] != null) {
      final h = (r['h'] as String).toLowerCase(), sh = (r['sh'] as String).toLowerCase();
      for (final s in SourceStore.instance.sources) {
        if (s.host.toLowerCase() == h && s.share.toLowerCase() == sh) return MediaItem(sourceId: s.id, path: path);
      }
      // not added in Orpheus here, but mounted (M:, /mnt/nas/...): play it as a local file
      final local = NasPath.toLocal(r['h'] as String, r['sh'] as String, path);
      if (local != null) return MediaItem(path: local);
      return MediaItem(sourceId: 'nas|${r['h']}|${r['sh']}', path: path);
    }
    return MediaItem(sourceId: r['id'] as String?, path: path); // old v1 form
  }

  static Map<String, dynamic> encode(SavedPlaylist l) => {
        'id': l.id,
        'name': l.name,
        'updated': l.updated.toUtc().toIso8601String(),
        if (l.deleted) 'deleted': true,
        if (!l.deleted) 'items': [for (final i in l.items) refOf(i)],
      };

  static SavedPlaylist decode(Map<String, dynamic> j) {
    final raw = [for (final e in (j['items'] as List? ?? const [])) e as Map<String, dynamic>];
    var updated = DateTime.tryParse((j['updated'] ?? '') as String)?.toLocal() ?? DateTime(2000);
    // old device paths that turn out to be on the NAS: converted, and the playlist counts as
    // changed so the NAS form wins over every device's old copy
    if (raw.any((r) => r['l'] != null && NasPath.resolve(r['l'] as String) != null)) updated = DateTime.now();
    return SavedPlaylist(
      id: j['id'] as String,
      name: (j['name'] ?? '') as String,
      updated: updated,
      deleted: j['deleted'] == true,
      items: [for (final r in raw) itemOf(r)],
    );
  }

  /// Newest change per playlist wins; old tombstones are dropped.
  @visibleForTesting
  static List<SavedPlaylist> merge(List<SavedPlaylist> a, List<SavedPlaylist> b, {DateTime? now}) {
    final byId = <String, SavedPlaylist>{};
    for (final l in [...a, ...b]) {
      final have = byId[l.id];
      if (have == null || l.updated.isAfter(have.updated)) byId[l.id] = l;
    }
    final cutoff = (now ?? DateTime.now()).subtract(_keepTombstones);
    return byId.values.where((l) => !l.deleted || l.updated.isAfter(cutoff)).toList();
  }

  // ---- local copy ---------------------------------------------------------------------------

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _storage = prefs.getString(_storageKey);
    final raw = prefs.getString(_key) ?? prefs.getString(_oldKey);
    if (raw != null) {
      try {
        _lists = [
          for (final e in jsonDecode(raw) as List)
            prefs.getString(_key) != null ? decode(e as Map<String, dynamic>) : _decodeV1(e as Map<String, dynamic>),
        ];
      } catch (_) {
        _lists = [];
      }
    }
    notifyListeners();
  }

  static SavedPlaylist _decodeV1(Map<String, dynamic> j) => SavedPlaylist(
        id: j['id'] as String,
        name: j['name'] as String,
        updated: DateTime.tryParse((j['updated'] ?? '') as String),
        items: [
          for (final e in (j['items'] as List? ?? const []))
            MediaItem(sourceId: (e as Map<String, dynamic>)['s'] as String?, path: e['p'] as String),
        ],
      );

  /// For tests: forget everything in memory.
  @visibleForTesting
  void reset() {
    _lists = [];
    _storage = null;
  }

  Future<void> _saveLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode([for (final l in _lists) encode(l)]));
    notifyListeners();
  }

  Future<void> _changed() async {
    await _saveLocal();
    unawaited(sync());
  }

  // ---- sync with the NAS --------------------------------------------------------------------

  /// Reads the NAS file, merges, writes back if anything differs. Safe to call any time;
  /// overlapping calls are folded into one more run.
  Future<void> sync() async {
    final sid = storageSourceId;
    if (sid == null) return;
    if (syncing) {
      _again = true;
      return;
    }
    syncing = true;
    notifyListeners();
    try {
      // songs on a share this device has added since: point them at it
      for (final l in _lists) {
        bool remap(MediaItem i) =>
            i.sourceId?.startsWith('nas|') == true || (i.sourceId == null && NasPath.resolve(i.path) != null);
        if (l.items.any(remap)) l.items = [for (final i in l.items) remap(i) ? itemOf(refOf(i)) : i];
      }
      final pool = await SmbHub.instance.pool(sid);
      var remote = <SavedPlaylist>[];
      String remoteRaw = '';
      if (await pool.exists(nasFile)) {
        remoteRaw = utf8.decode(await pool.readFile(nasFile), allowMalformed: true);
        final j = jsonDecode(remoteRaw);
        final list = j is Map ? (j['playlists'] as List? ?? const []) : const [];
        remote = [for (final e in list) decode(e as Map<String, dynamic>)];
      }
      _lists = merge(_lists, remote);
      await _saveLocal();
      final out = const JsonEncoder.withIndent('  ').convert({
        'about': 'Orpheus playlists, shared by every device. Edited by the app; songs are NAS host + share + path.',
        'version': 2,
        'playlists': [for (final l in _lists) encode(l)],
      });
      if (out != remoteRaw) {
        final data = Uint8List.fromList(utf8.encode(out));
        await pool.mkdir(nasDir, recursive: true);
        await pool.writeFile(nasFile, data);
        await pool.truncate(nasFile, data.length); // writeFile doesn't shorten an existing file
      }
      lastSync = DateTime.now();
      syncError = null;
    } on Smb2Exception catch (e) {
      syncError = e.type == Smb2ErrorType.accessDenied
          ? 'Your login can\'t save files on this NAS share, so playlists stay on this device. '
              'Choose a share you can write to under ⋮ → Where playlists are saved.'
          : 'Couldn\'t reach the NAS for playlists; changes are kept here and sent later.';
      debugPrint('playlist sync: $e');
    } catch (e) {
      syncError = 'Couldn\'t reach the NAS for playlists; changes are kept here and sent later.';
      debugPrint('playlist sync: $e');
    } finally {
      syncing = false;
      notifyListeners();
      if (_again) {
        _again = false;
        unawaited(sync());
      }
    }
  }

  // ---- edits --------------------------------------------------------------------------------

  /// Whether this device can play [i] (a song on a share it hasn't added can't).
  static bool playable(MediaItem i) => i.sourceId?.startsWith('nas|') != true;

  SavedPlaylist? byName(String name) {
    final n = name.trim().toLowerCase();
    for (final l in _lists) {
      if (!l.deleted && l.name.toLowerCase() == n) return l;
    }
    return null;
  }

  SavedPlaylist? byId(String id) {
    for (final l in _lists) {
      if (l.id == id && !l.deleted) return l;
    }
    return null;
  }

  /// Saves [items] under [name]; a playlist with the same name (any case) is replaced.
  Future<SavedPlaylist> save(String name, List<MediaItem> items) async {
    final clean = name.trim();
    final existing = byName(clean);
    if (existing != null) {
      existing
        ..name = clean
        ..items = List.of(items)
        ..updated = DateTime.now();
      await _changed();
      return existing;
    }
    final l = SavedPlaylist(id: DateTime.now().microsecondsSinceEpoch.toRadixString(36), name: clean, items: List.of(items));
    _lists.add(l);
    await _changed();
    return l;
  }

  Future<void> rename(SavedPlaylist l, String name) async {
    l
      ..name = name.trim()
      ..updated = DateTime.now();
    await _changed();
  }

  Future<void> removeSong(SavedPlaylist l, int i) async {
    if (i < 0 || i >= l.items.length) return;
    l.items.removeAt(i);
    l.updated = DateTime.now();
    await _changed();
  }

  Future<void> delete(SavedPlaylist l) async {
    l
      ..deleted = true
      ..items = []
      ..updated = DateTime.now();
    await _changed();
  }
}
