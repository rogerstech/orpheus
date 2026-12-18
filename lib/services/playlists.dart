import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// A saved list of songs (NAS or local files), in play order.
class SavedPlaylist {
  final String id;
  String name;
  List<MediaItem> items;
  DateTime updated;

  SavedPlaylist({required this.id, required this.name, required this.items, DateTime? updated})
      : updated = updated ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'updated': updated.toIso8601String(),
        'items': [
          for (final i in items) {if (i.sourceId != null) 's': i.sourceId, 'p': i.path},
        ],
      };

  factory SavedPlaylist.fromJson(Map<String, dynamic> j) => SavedPlaylist(
        id: j['id'] as String,
        name: j['name'] as String,
        updated: DateTime.tryParse((j['updated'] ?? '') as String),
        items: [
          for (final e in (j['items'] as List? ?? const []))
            MediaItem(sourceId: (e as Map<String, dynamic>)['s'] as String?, path: e['p'] as String),
        ],
      );
}

/// Saved playlists, kept in shared preferences on this device.
class PlaylistStore extends ChangeNotifier {
  PlaylistStore._();
  static final instance = PlaylistStore._();

  static const _key = 'playlists.v1';
  List<SavedPlaylist> _lists = [];

  /// Most recently changed first.
  List<SavedPlaylist> get playlists => List.unmodifiable(_lists..sort((a, b) => b.updated.compareTo(a.updated)));

  Future<void> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw != null) {
      try {
        _lists = [for (final e in jsonDecode(raw) as List) SavedPlaylist.fromJson(e as Map<String, dynamic>)];
      } catch (_) {
        _lists = [];
      }
    }
    notifyListeners();
  }

  /// For tests: forget everything in memory.
  @visibleForTesting
  void reset() => _lists = [];

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode([for (final l in _lists) l.toJson()]));
    notifyListeners();
  }

  SavedPlaylist? byName(String name) {
    final n = name.trim().toLowerCase();
    for (final l in _lists) {
      if (l.name.toLowerCase() == n) return l;
    }
    return null;
  }

  SavedPlaylist? byId(String id) {
    for (final l in _lists) {
      if (l.id == id) return l;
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
      await _persist();
      return existing;
    }
    final l = SavedPlaylist(id: DateTime.now().microsecondsSinceEpoch.toRadixString(36), name: clean, items: List.of(items));
    _lists.add(l);
    await _persist();
    return l;
  }

  Future<void> rename(SavedPlaylist l, String name) async {
    l
      ..name = name.trim()
      ..updated = DateTime.now();
    await _persist();
  }

  Future<void> removeSong(SavedPlaylist l, int i) async {
    if (i < 0 || i >= l.items.length) return;
    l.items.removeAt(i);
    l.updated = DateTime.now();
    await _persist();
  }

  Future<void> delete(SavedPlaylist l) async {
    _lists.removeWhere((x) => x.id == l.id);
    await _persist();
  }
}
