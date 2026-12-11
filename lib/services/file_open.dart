import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../screens/video_player.dart';
import 'audio.dart';

/// Files handed to Orpheus by the OS (double-click, "Open with", drag onto the
/// Dock/taskbar icon) and the "make Orpheus the default player" plumbing.
class FileOpen {
  FileOpen._();
  static final instance = FileOpen._();

  final navigatorKey = GlobalKey<NavigatorState>();
  static const _mac = MethodChannel('orpheus/files');
  final List<String> _queue = [];
  bool _ready = false;

  /// Call once from main() with the process arguments (Windows/Linux pass the
  /// file paths there; macOS sends them as open events through [_mac]).
  void init(List<String> args) {
    _queue.addAll(args.where((a) => !a.startsWith('-') && File(a).existsSync()));
    if (Platform.isMacOS) {
      _mac.setMethodCallHandler((call) async {
        if (call.method == 'open') open((call.arguments as List).cast<String>());
      });
    }
  }

  /// Call after the first frame: plays anything that arrived during startup.
  Future<void> ready() async {
    _ready = true;
    if (Platform.isMacOS) {
      try {
        final pending = await _mac.invokeMethod<List<Object?>>('takePending');
        _queue.addAll((pending ?? const []).cast<String>());
      } on MissingPluginException {
        // Older native side: nothing queued.
      }
    }
    if (_queue.isNotEmpty) {
      final paths = List.of(_queue);
      _queue.clear();
      open(paths);
    }
  }

  /// Plays local [paths]: videos in the video player, otherwise as a music queue.
  void open(List<String> paths) {
    if (paths.isEmpty) return;
    final nav = navigatorKey.currentState;
    if (!_ready || nav == null) {
      _queue.addAll(paths);
      return;
    }
    final items = paths.map((p) => MediaItem(path: p)).toList();
    final videos = items.where((i) => i.kind == MediaKind.video).toList();
    final audio = items.where((i) => i.kind == MediaKind.audio).toList();
    if (videos.isNotEmpty) {
      nav.push(MaterialPageRoute<void>(builder: (_) => VideoPlayerScreen(items: videos, start: 0)));
    } else if (audio.isNotEmpty) {
      AudioController.instance.playQueue(audio, 0);
    } else {
      // Unknown extension: let mpv try it as a video. It plays far more than any list.
      nav.push(MaterialPageRoute<void>(builder: (_) => VideoPlayerScreen(items: items, start: 0)));
    }
  }

  static bool get canBeDefault => Platform.isWindows || Platform.isMacOS;

  /// Windows: (re)writes the per-user registration so Orpheus shows up in
  /// "Open with" and Settings > Default apps. Cheap; runs only when the exe moved.
  Future<void> registerWindows() async {
    if (!Platform.isWindows) return;
    final exe = Platform.resolvedExecutable;
    final marker = File('${Platform.environment['LOCALAPPDATA']}\\Orpheus\\registered.txt');
    try {
      if (marker.existsSync() && marker.readAsStringSync() == '$exe|v1') return;
      final q = exe.replaceAll('\\', '\\\\');
      const progVideo = 'Orpheus.Video';
      const progAudio = 'Orpheus.Audio';
      final b = StringBuffer('Windows Registry Editor Version 5.00\r\n\r\n');
      void key(String k, Map<String, String> values) {
        b.write('[HKEY_CURRENT_USER\\$k]\r\n');
        values.forEach((n, v) => b.write('${n == '@' ? '@' : '"$n"'}="$v"\r\n'));
        b.write('\r\n');
      }

      for (final (prog, label) in [(progVideo, 'Video'), (progAudio, 'Audio')]) {
        key('Software\\Classes\\$prog', {'@': 'Orpheus $label', 'FriendlyTypeName': 'Orpheus $label'});
        key('Software\\Classes\\$prog\\DefaultIcon', {'@': '\\"$q\\",0'});
        key('Software\\Classes\\$prog\\shell\\open', {'FriendlyAppName': 'Orpheus'});
        key('Software\\Classes\\$prog\\shell\\open\\command', {'@': '\\"$q\\" \\"%1\\"'});
      }
      final assoc = <String, String>{
        for (final e in associatedVideo) '.$e': progVideo,
        for (final e in associatedAudio) '.$e': progAudio,
      };
      key('Software\\Orpheus\\Capabilities', {
        'ApplicationName': 'Orpheus',
        'ApplicationDescription': 'Dark video and music player for your NAS and this PC',
        'ApplicationIcon': '\\"$q\\",0',
      });
      key('Software\\Orpheus\\Capabilities\\FileAssociations', assoc);
      key('Software\\RegisteredApplications', {'Orpheus': 'Software\\\\Orpheus\\\\Capabilities'});
      key('Software\\Classes\\Applications\\${exe.split('\\').last}\\SupportedTypes', {for (final e in assoc.keys) e: ''});
      for (final e in assoc.entries) {
        key('Software\\Classes\\${e.key}\\OpenWithProgids', {e.value: ''});
      }
      final reg = File('${Directory.systemTemp.path}\\orpheus-register.reg');
      // regedit's .reg format wants UTF-16 LE with a BOM.
      final units = b.toString().codeUnits;
      final bytes = <int>[0xFF, 0xFE];
      for (final u in units) {
        bytes..add(u & 0xFF)..add(u >> 8);
      }
      await reg.writeAsBytes(bytes);
      final r = await Process.run('reg', ['import', reg.path]);
      if (r.exitCode == 0) {
        marker.parent.createSync(recursive: true);
        marker.writeAsStringSync('$exe|v1');
      } else {
        debugPrint('reg import failed: ${r.stderr}');
      }
      reg.deleteSync();
    } catch (e) {
      debugPrint('registerWindows: $e');
    }
  }

  /// Returns a message to show the user.
  Future<String> makeDefault() async {
    if (Platform.isWindows) {
      await registerWindows();
      await Process.run('explorer.exe', ['ms-settings:defaultapps?registeredAppUser=Orpheus']);
      return 'In Default apps, set Orpheus for the file types you want (or use "Set default" at the top).';
    }
    if (Platform.isMacOS) {
      final failed = await _mac.invokeMethod<List<Object?>>('makeDefault', {
        'extensions': [...associatedVideo, ...associatedAudio],
      });
      final f = (failed ?? const []).cast<String>();
      return f.isEmpty
          ? 'Orpheus is now the default player for all video and audio types.'
          : 'Orpheus is the default for most types. macOS refused: ${f.join(', ')}';
    }
    return 'Not available on this platform.';
  }
}
