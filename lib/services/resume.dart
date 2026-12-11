import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Remembers where each video was stopped, so it picks up there next time.
class ResumeStore {
  ResumeStore._();
  static final instance = ResumeStore._();

  static const _key = 'resume.v1';
  static const _maxEntries = 400;
  Map<String, int> _pos = {};
  SharedPreferences? _prefs;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getString(_key);
    if (raw != null) _pos = Map<String, int>.from(jsonDecode(raw) as Map);
  }

  Duration? get(String key) {
    final s = _pos[key];
    return s == null ? null : Duration(seconds: s);
  }

  /// Saves [position] unless it is too near the start or the end to be worth resuming.
  void save(String key, Duration position, Duration duration) {
    if (duration.inSeconds < 120) return; // short clips and songs start over
    final atStart = position.inSeconds < 15;
    final atEnd = duration - position < const Duration(seconds: 30);
    if (atStart || atEnd) {
      _pos.remove(key);
    } else {
      _pos.remove(key); // re-insert so the newest are kept when trimming
      _pos[key] = position.inSeconds;
      while (_pos.length > _maxEntries) {
        _pos.remove(_pos.keys.first);
      }
    }
    _prefs?.setString(_key, jsonEncode(_pos));
  }
}
