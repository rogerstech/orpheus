import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// Saved NAS sources. Details live in shared preferences; passwords live in the
/// platform keychain (Keychain, Credential Manager, Keystore, libsecret).
class SourceStore extends ChangeNotifier {
  SourceStore._();
  static final instance = SourceStore._();

  static const _key = 'sources.v1';
  static const _secure = FlutterSecureStorage();
  List<NasSource> _sources = [];
  List<NasSource> get sources => List.unmodifiable(_sources);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      _sources = (jsonDecode(raw) as List).map((e) => NasSource.fromJson(e as Map<String, dynamic>)).toList();
    }
    notifyListeners();
  }

  NasSource? byId(String id) {
    for (final s in _sources) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_sources.map((s) => s.toJson()).toList()));
    notifyListeners();
  }

  Future<void> add(NasSource s, String password) async {
    _sources.removeWhere((x) => x.id == s.id);
    _sources.add(s);
    await setPassword(s.id, password);
    await _persist();
  }

  Future<void> remove(String id) async {
    _sources.removeWhere((x) => x.id == id);
    try {
      await _secure.delete(key: 'pw.$id');
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pwfallback.$id');
    await _persist();
  }

  /// Secure storage can be missing (for example a Linux desktop with no keyring
  /// running). Then the password falls back to app preferences, so the app still works.
  Future<void> setPassword(String id, String password) async {
    try {
      await _secure.write(key: 'pw.$id', value: password);
      return;
    } catch (e) {
      debugPrint('secure storage unavailable, using app preferences: $e');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pwfallback.$id', base64.encode(utf8.encode(password)));
  }

  Future<String> password(String id) async {
    try {
      final v = await _secure.read(key: 'pw.$id');
      if (v != null) return v;
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    final f = prefs.getString('pwfallback.$id');
    return f == null ? '' : utf8.decode(base64.decode(f));
  }
}
