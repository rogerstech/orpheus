// Queue behaviour against a real mpv player (needs libmpv + a sound device).
// Run: ORPHEUS_PLAYER_TEST=1 flutter test test/queue_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:orpheus/models.dart';
import 'package:orpheus/services/audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> settle([int ms = 600]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  final enabled = Platform.environment['ORPHEUS_PLAYER_TEST'] == '1';
  late Directory dir;
  late List<MediaItem> songs;

  setUpAll(() async {
    if (!enabled) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    MediaKit.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('orpheus-queue');
    songs = [];
    for (var i = 0; i < 7; i++) {
      final f = '${dir.path}/song$i.wav';
      final r = await Process.run('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'sine=frequency=${300 + i * 50}:duration=${i == 0 ? 3 : 20}', '-y', f]);
      expect(r.exitCode, 0, reason: r.stderr.toString());
      songs.add(MediaItem(path: f));
    }
  });

  tearDownAll(() async {
    if (enabled) await dir.delete(recursive: true);
  });

  List<String> names(AudioController a) => [for (final q in a.queue) q.title];

  test('play next, add to queue, shuffle on/off, remove, repeat, auto-advance', () async {
    final a = AudioController.instance;
    await settle(300);
    expect(a.shuffle, isFalse);
    expect(a.repeat, LoopMode.off);

    // a 5-song queue starting on song 0 (3 s long)
    await a.playQueue(songs.sublist(0, 5), 0);
    await settle(800);
    expect(names(a), ['song0', 'song1', 'song2', 'song3', 'song4']);
    expect(a.current!.title, 'song0');

    // play next: song5 right after the playing song; add to queue: song6 at the end
    await a.enqueue([songs[5]], next: true);
    await a.enqueue([songs[6]], next: false);
    await settle();
    expect(names(a), ['song0', 'song5', 'song1', 'song2', 'song3', 'song4', 'song6']);
    expect(a.current!.title, 'song0', reason: 'adding must not change the playing song');

    // shuffle on: playing song moves to the top, everything else still there
    await a.toggleShuffle();
    await settle();
    expect(a.shuffle, isTrue);
    expect(a.index, 0);
    expect(a.current!.title, 'song0');
    expect(names(a).toSet(), {'song0', 'song1', 'song2', 'song3', 'song4', 'song5', 'song6'});
    expect(a.player.state.playing, isTrue, reason: 'shuffling must not stop playback');
    expect([for (final m in a.unshuffledQueue) m.title], ['song0', 'song5', 'song1', 'song2', 'song3', 'song4', 'song6'],
        reason: 'Save as playlist keeps the unshuffled order');

    // shuffle off: original order back (including what we added), still on song0
    await a.toggleShuffle();
    await settle();
    expect(names(a), ['song0', 'song5', 'song1', 'song2', 'song3', 'song4', 'song6']);
    expect(a.current!.title, 'song0');

    // remove song2
    await a.removeAt(3);
    await settle();
    expect(names(a), ['song0', 'song5', 'song1', 'song3', 'song4', 'song6']);

    // repeat modes reach mpv
    final native = a.player.platform as NativePlayer;
    await a.cycleRepeat(); // all
    expect(a.repeat, LoopMode.all);
    expect(await native.getProperty('loop-playlist'), 'inf');
    await a.cycleRepeat(); // one
    expect(a.repeat, LoopMode.one);
    expect(await native.getProperty('loop-file'), 'inf');
    await a.cycleRepeat(); // off
    expect(a.repeat, LoopMode.off);
    expect(await native.getProperty('loop-file'), 'no');

    // song0 is 3 s long: the queue moves on to the song we put next
    await settle(3500);
    expect(a.current!.title, 'song5');
    expect(a.info.title, 'song5');

    await a.stop();
  }, skip: !enabled, timeout: const Timeout(Duration(seconds: 60)));
}
