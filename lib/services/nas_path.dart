import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'sources.dart';

/// A NAS share mounted into this device's own file system: a Windows mapped drive (M:),
/// a Linux CIFS mount (/mnt/nas/music) or a macOS SMB volume (/Volumes/music).
class NasMount {
  final String host, share;

  /// Folder inside the share the mount starts at ('' = the share itself), '/'-separated.
  final String root;

  /// Where it is mounted here (M:, /mnt/nas/music).
  final String local;

  const NasMount({required this.host, required this.share, this.root = '', required this.local});

  NasMount withHost(String h) => NasMount(host: h, share: share, root: root, local: local);

  @override
  String toString() => '//$host/$share/$root -> $local';
}

typedef NasRef = ({String host, String share, String path});

/// Turns local paths of files on the NAS into NAS host + share + path (the form playlists are
/// always saved in), and back. So a song added from M:\Music\... on Windows plays from
/// /mnt/nas/music/Music/... on Linux, or through a share added in Orpheus, on any device.
class NasPath {
  static List<NasMount> _mounts = const [];

  static List<NasMount> get mounts => _mounts;

  @visibleForTesting
  static set mounts(List<NasMount> m) => _mounts = m;

  static bool get _caseless => Platform.isWindows || Platform.isMacOS;

  /// Reads this device's NAS mounts. Call at startup (after the sources are loaded) and before
  /// saving a playlist. Never throws; at most a few seconds.
  static Future<void> refresh() async {
    try {
      var found = <NasMount>[];
      if (Platform.isWindows) {
        found = [
          ...parseNetUse(await _run('net', ['use'])),
          ...parseRegNetwork(await _run('reg', ['query', r'HKCU\Network', '/s'])),
        ];
      } else if (Platform.isLinux) {
        found = parseProcMounts(await File('/proc/mounts').readAsString());
      } else if (Platform.isMacOS) {
        found = parseMacMount(await _run('/sbin/mount', const []));
      }
      // one entry per local path (net use and the registry often both list a drive)
      final byLocal = <String, NasMount>{};
      for (final m in found) {
        byLocal.putIfAbsent(_caseless ? m.local.toLowerCase() : m.local, () => m);
      }
      _mounts = await _alignHosts(byLocal.values.toList());
    } catch (e) {
      debugPrint('nas mounts: $e');
    }
  }

  static Future<String> _run(String exe, List<String> args) async {
    try {
      final r = await Process.run(exe, args).timeout(const Duration(seconds: 4));
      return r.stdout is String ? r.stdout as String : '';
    } catch (_) {
      return '';
    }
  }

  /// A mount by name (\\ROGERSMEDIA\music) and a share added by address (10.10.0.160) are the
  /// same NAS: use the added share's host name, so both forms save identically.
  static Future<List<NasMount>> _alignHosts(List<NasMount> found) async {
    final hosts = {for (final s in SourceStore.instance.sources) s.host};
    if (hosts.isEmpty) return found;
    final ipsOf = <String, Set<String>>{};
    Future<Set<String>> ips(String h) async => ipsOf[h] ??= await () async {
          try {
            final a = await InternetAddress.lookup(h).timeout(const Duration(seconds: 2));
            return {for (final x in a) x.address};
          } catch (_) {
            return <String>{h};
          }
        }();
    final out = <NasMount>[];
    for (final m in found) {
      var host = m.host;
      if (!hosts.any((h) => h.toLowerCase() == host.toLowerCase())) {
        final mine = await ips(host);
        for (final h in hosts) {
          if ((await ips(h)).intersection(mine).isNotEmpty) {
            host = h;
            break;
          }
        }
      }
      out.add(m.withHost(host));
    }
    return out;
  }

  // ---- local path <-> NAS ---------------------------------------------------------------------

  /// The NAS location of a local file path, or null if it isn't on a NAS.
  static NasRef? resolve(String localPath) {
    final unc = _unc(localPath);
    if (unc != null) return unc;
    final p = _norm(localPath);
    NasMount? best;
    for (final m in _mounts) {
      final l = _norm(m.local);
      if (_starts(p, l) && (best == null || l.length > _norm(best.local).length)) best = m;
    }
    if (best == null) return null;
    final rest = p.substring(_norm(best.local).length).replaceAll(RegExp(r'^/+'), '');
    final path = [if (best.root.isNotEmpty) best.root, if (rest.isNotEmpty) rest].join('/');
    return (host: best.host, share: best.share, path: path);
  }

  /// This device's own path to a NAS file, through a mount, or null if the share isn't mounted.
  static String? toLocal(String host, String share, String path) {
    final h = host.toLowerCase(), sh = share.toLowerCase();
    NasMount? best;
    for (final m in _mounts) {
      if (m.host.toLowerCase() != h || m.share.toLowerCase() != sh) continue;
      final root = m.root.toLowerCase();
      final lp = path.toLowerCase();
      if (root.isNotEmpty && lp != root && !lp.startsWith('$root/')) continue;
      if (best == null || m.root.length > best.root.length) best = m;
    }
    if (best == null) return null;
    final rest = best.root.isEmpty ? path : path.substring(best.root.length).replaceAll(RegExp(r'^/+'), '');
    final sep = Platform.isWindows ? r'\' : '/';
    final base = best.local.replaceAll(RegExp(r'[\\/]+$'), '');
    return rest.isEmpty ? base : '$base$sep${rest.replaceAll('/', sep)}';
  }

  static String _norm(String p) {
    var s = p.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    return _caseless ? s.toLowerCase() : s;
  }

  // must keep the original case in the returned path, so compare on normalized copies only
  static bool _starts(String p, String prefix) => p == prefix || p.startsWith('$prefix/');

  /// \\host\share\rest (Windows UNC path)
  static NasRef? _unc(String p) {
    final m = RegExp(r'^[\\/]{2}([^\\/]+)[\\/]+([^\\/]+)(?:[\\/]+(.*))?$').firstMatch(p);
    if (m == null || !(Platform.isWindows || p.startsWith(r'\\'))) return null;
    final host = m[1]!;
    if (host == '?' || host == '.') return null; // \\?\C:\..., \\.\device
    final rest = (m[3] ?? '').replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final hostFix = _mounts
        .firstWhere((x) => x.share.toLowerCase() == m[2]!.toLowerCase() && x.host.toLowerCase() == host.toLowerCase(),
            orElse: () => NasMount(host: host, share: m[2]!, local: ''))
        .host;
    return (host: hostFix, share: m[2]!, path: rest);
  }

  // ---- parsers (pure, tested) -----------------------------------------------------------------

  static NasMount? _fromRemote(String remote, String local) {
    final m = RegExp(r'^[\\/]{2}([^\\/]+)[\\/]+([^\\/]+)(?:[\\/]+(.*))?$').firstMatch(remote.trim());
    if (m == null) return null;
    final root = (m[3] ?? '').replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');
    return NasMount(host: m[1]!, share: m[2]!, root: root, local: local);
  }

  /// `net use` output: "OK  M:  \\10.10.0.160\music  Microsoft Windows Network"
  static List<NasMount> parseNetUse(String out) {
    final res = <NasMount>[];
    for (final line in out.split(RegExp(r'\r?\n'))) {
      final m = RegExp(r'^\S*\s+([A-Za-z]:)\s+(\\\\\S.*?)(?:\s{2,}|$)').firstMatch(line);
      if (m == null) continue;
      final x = _fromRemote(m[2]!, m[1]!.toUpperCase());
      if (x != null) res.add(x);
    }
    return res;
  }

  /// `reg query HKCU\Network /s`: persistent mapped drives, even when not connected yet.
  static List<NasMount> parseRegNetwork(String out) {
    final res = <NasMount>[];
    String? drive;
    for (final line in out.split(RegExp(r'\r?\n'))) {
      final k = RegExp(r'^HKEY_CURRENT_USER\\Network\\([A-Za-z])\s*$', caseSensitive: false).firstMatch(line.trim());
      if (k != null) {
        drive = '${k[1]!.toUpperCase()}:';
        continue;
      }
      final v = RegExp(r'^\s*RemotePath\s+REG_\w+\s+(.+)$').firstMatch(line);
      if (v != null && drive != null) {
        final x = _fromRemote(v[1]!, drive);
        if (x != null) res.add(x);
      }
    }
    return res;
  }

  /// /proc/mounts: "//10.10.0.160/music /mnt/nas/music cifs rw,... 0 0" (spaces as \040)
  static List<NasMount> parseProcMounts(String out) {
    String unescape(String s) =>
        s.replaceAllMapped(RegExp(r'\\([0-7]{3})'), (m) => String.fromCharCode(int.parse(m[1]!, radix: 8)));
    final res = <NasMount>[];
    for (final line in out.split('\n')) {
      final f = line.split(' ');
      if (f.length < 3 || !const {'cifs', 'smb3', 'smbfs'}.contains(f[2])) continue;
      final x = _fromRemote(unescape(f[0]), unescape(f[1]));
      if (x != null) res.add(x);
    }
    return res;
  }

  /// macOS `mount`: "//arogers@10.10.0.160/music on /Volumes/music (smbfs, nodev, ...)"
  static List<NasMount> parseMacMount(String out) {
    final res = <NasMount>[];
    for (final line in out.split('\n')) {
      final m = RegExp(r'^//(?:[^@/]*@)?([^/]+)/(.+?) on (.+) \(smbfs').firstMatch(line);
      if (m == null) continue;
      final host = Uri.decodeComponent(m[1]!.split(':').first);
      final x = _fromRemote('//$host/${Uri.decodeComponent(m[2]!)}', m[3]!);
      if (x != null) res.add(x);
    }
    return res;
  }
}
