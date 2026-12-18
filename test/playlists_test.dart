import 'package:flutter_test/flutter_test.dart';
import 'package:orpheus/models.dart';
import 'package:orpheus/services/playlists.dart';
import 'package:orpheus/services/sources.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> withSources(List<Map<String, String>> sources) async {
    SharedPreferences.setMockInitialValues({
      'sources.v1': '[${sources.map((s) => '{"id":"${s['id']}","name":"${s['id']}","host":"${s['host']}","share":"${s['share']}"}').join(',')}]',
    });
    await SourceStore.instance.load();
    PlaylistStore.instance.reset();
  }

  setUp(() => withSources([{'id': 'mac1', 'host': '10.10.0.160', 'share': 'music'}]));

  const a = MediaItem(sourceId: 'mac1', path: 'Album/01 One.flac');
  const b = MediaItem(sourceId: 'mac1', path: 'Album/02 Two.flac');
  const local = MediaItem(path: '/Users/me/Music/three.mp3');

  test('save, reload, same name replaces (any case)', () async {
    final s = PlaylistStore.instance;
    await s.save('Road Trip', [a, b, local]);
    s.reset();
    await s.load();
    expect(s.playlists.single.name, 'Road Trip');
    expect([for (final i in s.playlists.single.items) i.key], [a.key, b.key, local.key]);
    await s.save('road trip ', [b]);
    expect(s.playlists.length, 1);
    expect(s.playlists.single.items.single.key, b.key);
  });

  test('rename, remove a song, delete leaves a tombstone', () async {
    final s = PlaylistStore.instance;
    final l = await s.save('Mix', [a, b]);
    await s.rename(l, 'Evening');
    expect(s.byName('evening')?.id, l.id);
    await s.removeSong(l, 0);
    expect(l.items.single.key, b.key);
    await s.delete(l);
    expect(s.playlists, isEmpty);
    expect(s.byId(l.id), isNull);
    expect(PlaylistStore.encode(l)['deleted'], isTrue);
  });

  test('songs are stored by host + share, and map to another device\'s own source id', () async {
    final ref = PlaylistStore.refOf(a);
    expect(ref, {'h': '10.10.0.160', 'sh': 'music', 'p': 'Album/01 One.flac'});
    // "another device": same share added under a different id and different letter case
    await withSources([{'id': 'win7', 'host': '10.10.0.160', 'share': 'Music'}]);
    final there = PlaylistStore.itemOf(ref);
    expect(there.sourceId, 'win7');
    expect(PlaylistStore.playable(there), isTrue);
    // a device without that share keeps the song, marked unplayable, and writes it back unchanged
    await withSources([]);
    final missing = PlaylistStore.itemOf(ref);
    expect(PlaylistStore.playable(missing), isFalse);
    expect(PlaylistStore.refOf(missing), ref);
  });

  test('merge: newest change wins, deletes spread, old tombstones expire', () {
    final t0 = DateTime(2026, 12, 1);
    SavedPlaylist p(String id, String name, DateTime t, {bool del = false}) =>
        SavedPlaylist(id: id, name: name, items: const [], updated: t, deleted: del);
    final mine = [p('x', 'Old name', t0), p('y', 'Mine only', t0), p('z', 'Gone', t0)];
    final theirs = [p('x', 'New name', t0.add(const Duration(hours: 1))), p('w', 'Theirs only', t0),
      p('z', 'Gone', t0.add(const Duration(minutes: 5)), del: true)];
    final m = {for (final l in PlaylistStore.merge(mine, theirs, now: t0.add(const Duration(days: 1)))) l.id: l};
    expect(m['x']!.name, 'New name');
    expect(m.keys, containsAll(['w', 'y']));
    expect(m['z']!.deleted, isTrue);
    final later = PlaylistStore.merge([m['z']!], const [], now: t0.add(const Duration(days: 365)));
    expect(later, isEmpty, reason: 'tombstones are dropped after 180 days');
  });
}
