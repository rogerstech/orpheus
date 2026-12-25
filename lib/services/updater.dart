import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// "Check for updates": the latest release of the public binaries repo, like Titan Scythe.
/// Click-only (never checks by itself). Every download is checked against the release's
/// SHA256SUMS.txt before anything is installed.
///
/// Release assets (made by tool/release.sh):
///   Orpheus-windows-x64.zip   Windows (unzipped over the current folder)
///   Orpheus-macos.zip         macOS app bundle (ditto zip; swapped in place)
///   Orpheus-macos.dmg         macOS, for manual installs only
///   Orpheus-android.apk       Android (handed to the system installer)
///   Orpheus-linux-x64.tar.gz  Linux x64 bundle folder (swapped in place)
///   SHA256SUMS.txt
class Updater {
  static const repo = 'rogerstech/orpheus-releases';
  static const releasesPage = 'https://github.com/$repo/releases/latest';

  static Future<String> currentVersion() async => (await PackageInfo.fromPlatform()).version;

  /// The asset this platform installs from, or null where the app can't update itself.
  static String? get assetName {
    if (Platform.isWindows) return 'Orpheus-windows-x64.zip';
    if (Platform.isMacOS) return 'Orpheus-macos.zip';
    if (Platform.isAndroid) return 'Orpheus-android.apk';
    if (Platform.isLinux && Abi.current() == Abi.linuxX64) return 'Orpheus-linux-x64.tar.gz';
    return null;
  }

  static Future<Release> latest() async {
    final json = await _getJson('https://api.github.com/repos/$repo/releases/latest');
    final tag = (json['tag_name'] as String?) ?? '';
    final assets = <String, String>{
      for (final a in (json['assets'] as List? ?? const []))
        (a as Map)['name'] as String: a['browser_download_url'] as String,
    };
    return Release(
      version: tag.startsWith('v') ? tag.substring(1) : tag,
      notes: (json['body'] as String?)?.trim() ?? '',
      assets: assets,
      size: {
        for (final a in (json['assets'] as List? ?? const []))
          (a as Map)['name'] as String: (a['size'] as num?)?.toInt() ?? 0,
      },
    );
  }

  /// True when [a] is a newer version than [b] (x.y.z, missing parts are 0).
  static bool isNewer(String a, String b) {
    List<int> parts(String v) => v.split('+').first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
      if (p != q) return p > q;
    }
    return false;
  }

  /// Downloads this platform's asset, verifies its SHA-256 and returns the file.
  static Future<File> download(Release r, void Function(double progress) onProgress) async {
    final name = assetName;
    if (name == null || !r.assets.containsKey(name)) {
      throw UpdateError('This release has no download for this device.');
    }
    if (!r.assets.containsKey('SHA256SUMS.txt')) throw UpdateError('This release has no checksums, so it was not installed.');
    final sums = await _getText(r.assets['SHA256SUMS.txt']!);
    final want = RegExp('^([0-9a-fA-F]{64})\\s+\\*?${RegExp.escape(name)}\\s*\$', multiLine: true).firstMatch(sums)?.group(1)?.toLowerCase();
    if (want == null) throw UpdateError('The checksum list doesn\'t cover $name, so it was not installed.');

    final dir = Directory('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}orpheus-update');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}$name');

    final client = HttpClient()..userAgent = 'Orpheus-updater';
    try {
      final req = await client.getUrl(Uri.parse(r.assets[name]!));
      final res = await req.close();
      if (res.statusCode != 200) throw UpdateError('Download failed (HTTP ${res.statusCode}).');
      final total = res.contentLength > 0 ? res.contentLength : (r.size[name] ?? 0);
      final sink = file.openWrite();
      final hashSink = _DigestSink();
      final hasher = sha256.startChunkedConversion(hashSink);
      var got = 0;
      await for (final chunk in res) {
        sink.add(chunk);
        hasher.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
      await sink.close();
      hasher.close();
      if (hashSink.value.toString() != want) {
        file.deleteSync();
        throw UpdateError('The download didn\'t match its checksum, so it was not installed. Try again.');
      }
    } finally {
      client.close(force: true);
    }
    return file;
  }

  /// Installs [file]. On Windows and macOS this starts a helper and the app must then exit
  /// (returns true); on Android the system installer opens (returns false).
  static Future<bool> install(File file) async {
    if (Platform.isAndroid) {
      final r = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
      if (r.type != ResultType.done) throw UpdateError('Android couldn\'t open the installer: ${r.message}');
      return false;
    }
    if (Platform.isWindows) return _installWindows(file);
    if (Platform.isMacOS) return _installMac(file);
    if (Platform.isLinux) return _installLinux(file);
    throw UpdateError('Updates aren\'t supported on this device.');
  }

  static Future<bool> _installWindows(File zip) async {
    final exe = Platform.resolvedExecutable;
    final appDir = File(exe).parent.path;
    _checkWritable(appDir);
    final work = zip.parent.path;
    final fresh = '$work\\new';
    String q(String v) => "'${v.replaceAll("'", "''")}'";
    final r = await Process.run('powershell', [
      '-NoProfile', '-NonInteractive', '-Command',
      'Expand-Archive -LiteralPath ${q(zip.path)} -DestinationPath ${q(fresh)} -Force',
    ]);
    if (r.exitCode != 0) throw UpdateError('Couldn\'t unpack the update: ${r.stderr}'.trim());
    // the zip holds the app folder's contents (Orpheus.exe at its root)
    final exeName = exe.split('\\').last.toLowerCase();
    final hasExe = Directory(fresh).listSync().any((f) => f is File && f.path.split('\\').last.toLowerCase() == exeName);
    if (!hasExe) throw UpdateError('The update doesn\'t contain $exeName.');
    // PowerShell helper, logged to update.log next to the download. It waits for this process
    // to exit (and ends it after 15 s if it lingers: libmpv threads can keep a closed app alive),
    // copies the new files over the old ones (no /MIR: never delete anything else in that
    // folder) and starts the app again, also when the copy failed, so Orpheus always comes back.
    final script = File('$work\\apply-update.ps1');
    script.writeAsStringSync(windowsHelper(work: work, fresh: fresh, appDir: appDir, exe: exe, pid: pid));
    // detached = no console window, so nothing flashes
    await Process.start('powershell', [
      '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', script.path,
    ], mode: ProcessStartMode.detached);
    return true;
  }

  /// The Windows update helper (PowerShell). Public for tests.
  @visibleForTesting
  static String windowsHelper(
      {required String work, required String fresh, required String appDir, required String exe, required int pid}) {
    String q(String v) => "'${v.replaceAll("'", "''")}'";
    return [
      '\$log = ${q('$work\\update.log')}',
      'function L(\$m) { Add-Content -LiteralPath \$log -Value ("{0}  {1}" -f (Get-Date -Format s), \$m) }',
      'L "update helper started; waiting for Orpheus (pid $pid) to close"',
      '\$p = Get-Process -Id $pid -ErrorAction SilentlyContinue',
      'if (\$p -and -not \$p.WaitForExit(15000)) { L "still running after 15 s, ending it"; Stop-Process -Id $pid -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 2 }',
      '\$ok = \$false',
      'for (\$i = 1; \$i -le 5 -and -not \$ok; \$i++) {',
      '  & robocopy ${q(fresh)} ${q(appDir)} /E /R:3 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null',
      '  \$rc = \$LASTEXITCODE; L "copy attempt \$(\$i): robocopy exit \$rc"',
      '  if (\$rc -lt 8) { \$ok = \$true } else { Start-Sleep -Seconds 2 }',
      '}',
      'if (\$ok) { L "files updated" } else { L "COPY FAILED: starting the old version" }',
      'Start-Process -FilePath ${q(exe)} -WorkingDirectory ${q(appDir)}',
      'L "started Orpheus again"',
      '',
    ].join('\r\n');
  }

  static Future<bool> _installMac(File zip) async {
    // .../Orpheus.app/Contents/MacOS/Orpheus -> .../Orpheus.app
    final bundle = File(Platform.resolvedExecutable).parent.parent.parent.path;
    if (!bundle.endsWith('.app')) throw UpdateError('Couldn\'t find the Orpheus app to replace.');
    _checkWritable(Directory(bundle).parent.path);
    final work = zip.parent.path;
    final r = await Process.run('/usr/bin/ditto', ['-x', '-k', zip.path, '$work/new']);
    if (r.exitCode != 0) throw UpdateError('Couldn\'t unpack the update: ${r.stderr}'.trim());
    final fresh = Directory('$work/new').listSync().whereType<Directory>().where((d) => d.path.endsWith('.app')).toList();
    if (fresh.isEmpty) throw UpdateError('The update doesn\'t contain the app.');
    final script = File('$work/apply-update.sh');
    String q(String s) => "'${s.replaceAll("'", "'\\''")}'";
    script.writeAsStringSync([
      '#!/bin/sh',
      'while kill -0 $pid 2>/dev/null; do sleep 0.5; done',
      'rm -rf ${q('$bundle.old')}',
      'mv ${q(bundle)} ${q('$bundle.old')} && /usr/bin/ditto ${q(fresh.first.path)} ${q(bundle)} && rm -rf ${q('$bundle.old')} || mv ${q('$bundle.old')} ${q(bundle)}',
      'open ${q(bundle)}',
      '',
    ].join('\n'));
    await Process.run('chmod', ['+x', script.path]);
    await Process.start('/bin/sh', [script.path], mode: ProcessStartMode.detached);
    return true;
  }

  static Future<bool> _installLinux(File tgz) async {
    // the bundle folder: .../orpheus/orpheus (exe) + lib/ + data/
    final exe = Platform.resolvedExecutable;
    final appDir = File(exe).parent.path;
    _checkWritable(File(appDir).parent.path);
    final work = tgz.parent.path;
    final fresh = Directory('$work/new');
    if (fresh.existsSync()) fresh.deleteSync(recursive: true);
    fresh.createSync(recursive: true);
    final r = await Process.run('tar', ['-xzf', tgz.path, '-C', fresh.path]);
    if (r.exitCode != 0) throw UpdateError('Couldn\'t unpack the update: ${r.stderr}'.trim());
    // the archive holds one folder, "orpheus/", with the executable inside
    final exeName = exe.split('/').last;
    final bundle = '${fresh.path}/orpheus';
    if (!File('$bundle/$exeName').existsSync()) throw UpdateError('The update doesn\'t contain $exeName.');
    final script = File('$work/apply-update.sh');
    String q(String s) => "'${s.replaceAll("'", "'\\''")}'";
    script.writeAsStringSync([
      '#!/bin/sh',
      'while kill -0 $pid 2>/dev/null; do sleep 0.5; done',
      'rm -rf ${q('$appDir.old')}',
      'mv ${q(appDir)} ${q('$appDir.old')} && mv ${q(bundle)} ${q(appDir)} && rm -rf ${q('$appDir.old')} || mv ${q('$appDir.old')} ${q(appDir)}',
      'setsid ${q(exe)} >/dev/null 2>&1 &',
      '',
    ].join('\n'));
    await Process.run('chmod', ['+x', script.path]);
    await Process.start('/bin/sh', [script.path], mode: ProcessStartMode.detached);
    return true;
  }

  static void _checkWritable(String dir) {
    final probe = File('$dir${Platform.pathSeparator}.orpheus-write-test');
    try {
      probe.writeAsStringSync('x');
      probe.deleteSync();
    } catch (_) {
      throw UpdateError('Orpheus can\'t write to its own folder ($dir), so it can\'t update itself. '
          'Move Orpheus to a folder you own, or update it by hand from $releasesPage');
    }
  }

  static Future<Map<String, dynamic>> _getJson(String url) async =>
      jsonDecode(await _getText(url, accept: 'application/vnd.github+json')) as Map<String, dynamic>;

  static Future<String> _getText(String url, {String? accept}) async {
    final client = HttpClient()..userAgent = 'Orpheus-updater';
    try {
      final req = await client.getUrl(Uri.parse(url));
      if (accept != null) req.headers.set(HttpHeaders.acceptHeader, accept);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) throw UpdateError('No releases published yet.');
      if (res.statusCode == 403) throw UpdateError('GitHub is limiting update checks right now. Try again in a while.');
      if (res.statusCode != 200) throw UpdateError('Update check failed (HTTP ${res.statusCode}).');
      return body;
    } on SocketException {
      throw UpdateError('Couldn\'t reach GitHub. Check the internet connection.');
    } finally {
      client.close(force: true);
    }
  }
}

class Release {
  final String version;
  final String notes;
  final Map<String, String> assets;
  final Map<String, int> size;
  const Release({required this.version, required this.notes, required this.assets, required this.size});
}

class UpdateError implements Exception {
  final String message;
  UpdateError(this.message);
  @override
  String toString() => message;
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
