// Shared playlists through a real SMB share: two "devices" (different source ids for the
// same share) see each other's saves and deletes. Runs only with the test share
// (ORPHEUS_TEST_HOST / ORPHEUS_TEST_PW), like smb_stream_test.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orpheus/models.dart';
import 'package:orpheus/services/playlists.dart';
import 'package:orpheus/services/smb_hub.dart';
import 'package:orpheus/services/sources.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final env = Platform.environment;
  final host = env['ORPHEUS_TEST_HOST'];
  final pw = env['ORPHEUS_TEST_PW'];
  final user = env['ORPHEUS_TEST_USER'] ?? 'orpheustest';
  final skip = host == null || pw == null ? 'set ORPHEUS_TEST_HOST / ORPHEUS_TEST_PW' : null;

  /// Becomes "a device" whose Music share has id [id]; [prefs] is that device's saved state.
  Future<void> device(String id, Map<String, Object> prefs) async {
    for (final s in List.of(SourceStore.instance.sources)) {
      await SmbHub.instance.forget(s.id);
      await SourceStore.instance.remove(s.id);
    }
    SharedPreferences.setMockInitialValues(prefs);
    await SourceStore.instance.load();
    await SourceStore.instance.add(NasSource(id: id, name: 'Music', host: host!, share: 'Music', user: user), pw!);
    PlaylistStore.instance.reset();
    await PlaylistStore.instance.load();
  }

  Future<Map<String, Object>> saved() async {
    final p = await SharedPreferences.getInstance();
    return {for (final k in p.getKeys()) if (k.startsWith('playlists.')) k: p.get(k)!};
  }

  Future<void> settle() async {
    await PlaylistStore.instance.sync();
    while (PlaylistStore.instance.syncing) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  test('two devices share saves, renames and deletes through the NAS file', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await device('macA', {});
    final pool = await SmbHub.instance.pool('macA');
    if (await pool.exists(PlaylistStore.nasFile)) await pool.deleteFile(PlaylistStore.nasFile);

    // Mac: save two playlists
    final ps = PlaylistStore.instance;
    await ps.save('Road Trip', const [MediaItem(sourceId: 'macA', path: 'Album/01 One.flac')]);
    await ps.save('Chill', const [MediaItem(sourceId: 'macA', path: 'Album/02 Two.flac')]);
    await settle();
    expect(ps.syncError, isNull);
    final macState = await saved();

    // Windows (fresh): gets both, mapped to its own source id; deletes one, renames the other
    await device('winB', {});
    await settle();
    expect(ps.playlists.map((l) => l.name), containsAll(['Road Trip', 'Chill']));
    final trip = ps.byName('road trip')!;
    expect(trip.items.single.sourceId, 'winB');
    await ps.delete(ps.byName('chill')!);
    await ps.rename(trip, 'Road Trip 2026');
    await settle();

    // back on the Mac, with its old local copy: the delete and rename arrive
    await device('macA', macState);
    await settle();
    expect(ps.playlists.map((l) => l.name).toList(), ['Road Trip 2026']);
    expect(ps.playlists.single.items.single.sourceId, 'macA');

    final text = String.fromCharCodes(await (await SmbHub.instance.pool('macA')).readFile(PlaylistStore.nasFile));
    expect(text, contains('"h": "$host"'));
    await (await SmbHub.instance.pool('macA')).deleteFile(PlaylistStore.nasFile);
  }, skip: skip);
}
