// End-to-end check of the NAS path: SMB listing → in-app stream server → ffprobe/mpv.
// Runs only when ORPHEUS_TEST_HOST and ORPHEUS_TEST_PW are set (needs a test share).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orpheus/models.dart';
import 'package:orpheus/services/smb_hub.dart';
import 'package:orpheus/services/sources.dart';
import 'package:orpheus/services/stream_server.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final env = Platform.environment;
  final host = env['ORPHEUS_TEST_HOST'];
  final pw = env['ORPHEUS_TEST_PW'];
  final user = env['ORPHEUS_TEST_USER'] ?? 'orpheustest';
  final skip = host == null || pw == null ? 'set ORPHEUS_TEST_HOST / ORPHEUS_TEST_PW' : null;

  setUpAll(() async {
    if (skip != null) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await StreamServer.instance.start();
    for (final share in ['Movies', 'Music']) {
      await SourceStore.instance.add(NasSource(id: share, name: share, host: host!, share: share, user: user), pw!);
    }
  });

  test('lists shares on the server', () async {
    final shares = await SmbHub.shares(host: host!, user: user, password: pw);
    expect(shares, containsAll(['Movies', 'Music']));
  }, skip: skip);

  test('lists folders first, then files', () async {
    final root = await SmbHub.instance.list('Movies', '');
    expect(root.map((e) => e.name), contains('Test Film'));
    final film = await SmbHub.instance.list('Movies', 'Test Film');
    expect(film.map((e) => e.name), containsAll(['Test Film.mkv', 'Test Film.en.srt']));
  }, skip: skip);

  test('stream server answers ranges exactly like the file', () async {
    const item = MediaItem(sourceId: 'Movies', path: 'Test Film/Test Film.mkv');
    final url = Uri.parse(StreamServer.instance.urlFor(item));
    final whole = await (await SmbHub.instance.pool('Movies')).readFileRange('Test Film/Test Film.mkv', offset: 1000000, length: 5000);
    // flutter_test fakes HttpClient (every call → 400), so use curl for real HTTP.
    Future<(int, List<int>)> get(Uri u, {String? range}) async {
      final tmp = File('${Directory.systemTemp.path}/orpheus-range-${u.hashCode}');
      final r = await Process.run('curl', ['-s', '-o', tmp.path, '-w', '%{http_code}', if (range != null) ...['-H', 'Range: $range'], u.toString()]);
      final body = tmp.existsSync() ? tmp.readAsBytesSync() : <int>[];
      if (tmp.existsSync()) tmp.deleteSync();
      return (int.parse(r.stdout.toString()), body);
    }

    final (code, body) = await get(url, range: 'bytes=1000000-1004999');
    expect(code, 206);
    expect(body.length, 5000);
    expect(body, whole);
    // Wrong token → 404, so other apps on the device can't use the server.
    final (bad, _) = await get(url.replace(path: '/nope/Movies/x'));
    expect(bad, 404);
  }, skip: skip);

  test('ffprobe reads the video through the stream (duration + tracks)', () async {
    final url = StreamServer.instance.urlFor(const MediaItem(sourceId: 'Movies', path: 'Test Film/Test Film.mkv'));
    final r = await Process.run('ffprobe', ['-v', 'error', '-show_entries', 'format=duration:stream=codec_type', '-of', 'csv=p=0', url]);
    expect(r.exitCode, 0, reason: r.stderr.toString());
    final out = r.stdout.toString();
    expect(out, contains('video'));
    expect(out, contains('audio'));
    final dur = double.parse(RegExp(r'(\d+\.\d+)').firstMatch(out)![1]!);
    expect(dur, closeTo(180, 1));
  }, skip: skip);

  test('mpv plays and seeks to 2:30 through the stream', () async {
    final url = StreamServer.instance.urlFor(const MediaItem(sourceId: 'Movies', path: 'Test Film/Test Film.mkv'));
    final sw = Stopwatch()..start();
    final r = await Process.run('mpv', ['--no-config', '--vo=null', '--ao=null', '--start=150', '--length=3', '--msg-level=all=error,cplayer=info', url]);
    sw.stop();
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(r.stdout.toString(), contains('Exiting... (End of file)'));
    expect(sw.elapsed, lessThan(const Duration(seconds: 20)));
  }, skip: skip);

  test('mpv plays a FLAC song with its tags through the stream', () async {
    final url = StreamServer.instance.urlFor(const MediaItem(sourceId: 'Music', path: 'Test Artist/Test Album/02 - Song 2.flac'));
    final r = await Process.run('mpv', ['--no-config', '--vo=null', '--ao=null', '--length=2', '--term-playing-msg=TAGS ${'\${metadata/by-key/Artist}'} | ${'\${metadata/by-key/Title}'}', url]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(r.stdout.toString(), contains('TAGS Test Artist | Song 2'));
  }, skip: skip);
}
