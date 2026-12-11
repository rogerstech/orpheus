import 'package:dart_smb2/dart_smb2.dart';

import '../models.dart';
import 'sources.dart';

/// One connection pool per NAS source, opened on first use and reused.
class SmbHub {
  SmbHub._();
  static final instance = SmbHub._();

  final _pools = <String, Future<Smb2Pool>>{};

  Future<Smb2Pool> pool(String sourceId) {
    return _pools.putIfAbsent(sourceId, () async {
      final s = SourceStore.instance.byId(sourceId);
      if (s == null) throw StateError('Unknown NAS source');
      try {
        return await Smb2Pool.connect(
          host: s.host,
          share: s.share,
          user: s.user.isEmpty ? null : s.user,
          password: await SourceStore.instance.password(s.id),
          domain: s.domain.isEmpty ? null : s.domain,
          workers: 4,
          interactiveWorkers: 1, // keeps folder listings snappy while a file streams
        );
      } catch (_) {
        _pools.remove(sourceId); // let the next call try again
        rethrow;
      }
    });
  }

  Future<void> forget(String sourceId) async {
    final f = _pools.remove(sourceId);
    if (f != null) {
      try {
        await (await f).disconnect();
      } catch (_) {}
    }
  }

  /// Lists a folder: folders first, then files, both A→Z, hidden entries dropped.
  Future<List<Smb2DirEntry>> list(String sourceId, String path) async {
    final pool = await this.pool(sourceId);
    final entries = await pool.listDirectory(path);
    entries.removeWhere((e) => e.name == '.' || e.name == '..' || e.name.startsWith('.') || e.name.startsWith('@') || e.name == '#recycle');
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  static Future<List<String>> shares({
    required String host,
    String? user,
    String? password,
    String? domain,
  }) async {
    final list = await Smb2Pool.listSharesOn(host: host, user: user, password: password, domain: domain);
    return list.where((s) => s.baseType == Smb2ShareType.diskTree && !s.name.endsWith(r'$')).map((s) => s.name).toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  static String join(String dir, String name) => dir.isEmpty ? name : '$dir/$name';
}

extension MediaItemNas on MediaItem {
  NasSource? get source => sourceId == null ? null : SourceStore.instance.byId(sourceId!);
}
