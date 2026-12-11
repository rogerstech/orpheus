import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// Saved NAS sources. Details live in shared preferences; passwords live in the
/// platform keychain (see [setPassword] for Linux).
class SourceStore extends ChangeNotifier {
  SourceStore._();
  static final instance = SourceStore._();

  static const _key = 'sources.v1';
  // macOS builds are ad-hoc signed (self-install, no Apple team ID), and the
  // data-protection keychain refuses those (-34018), so use the login keychain.
  static const _secure = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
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
    await _deletePassword(id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pwfallback.$id');
    await _persist();
  }

  /// Passwords go in the OS keychain on Windows, macOS, iOS and Android.
  ///
  /// Linux is different: the keyring plugin crashes the whole app (an uncaught
  /// C++ LibsecretError) when no Secret Service is running, and many Linux setups
  /// have none. So on Linux the passwords live in ~/.config/orpheus/passwords.json,
  /// readable only by your user (0600), the way most Linux apps keep theirs.
  bool get _useKeychain => !Platform.isLinux;

  File get _linuxFile {
    final base = Platform.environment['XDG_CONFIG_HOME'] ?? '${Platform.environment['HOME']}/.config';
    return File('$base/orpheus/passwords.json');
  }

  Future<Map<String, String>> _readLinux() async {
    final f = _linuxFile;
    if (!await f.exists()) return {};
    return Map<String, String>.from(jsonDecode(await f.readAsString()) as Map);
  }

  Future<void> _writeLinux(Map<String, String> all) async {
    final f = _linuxFile;
    await f.parent.create(recursive: true);
    await Process.run('chmod', ['700', f.parent.path]);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString('');
    await Process.run('chmod', ['600', tmp.path]); // private before the secret goes in
    await tmp.writeAsString(jsonEncode(all), flush: true);
    await tmp.rename(f.path);
  }

  Future<void> setPassword(String id, String password) async {
    if (!_useKeychain) {
      final all = await _readLinux();
      all[id] = password;
      return _writeLinux(all);
    }
    try {
      await _secure.write(key: 'pw.$id', value: password);
      return;
    } catch (e) {
      debugPrint('keychain unavailable, using app preferences: $e');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pwfallback.$id', base64.encode(utf8.encode(password)));
  }

  Future<String> password(String id) async {
    if (!_useKeychain) return (await _readLinux())[id] ?? '';
    try {
      final v = await _secure.read(key: 'pw.$id');
      if (v != null) return v;
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    final f = prefs.getString('pwfallback.$id');
    return f == null ? '' : utf8.decode(base64.decode(f));
  }

  Future<void> _deletePassword(String id) async {
    if (!_useKeychain) {
      final all = await _readLinux();
      if (all.remove(id) != null) await _writeLinux(all);
      return;
    }
    try {
      await _secure.delete(key: 'pw.$id');
    } catch (_) {}
  }
}
