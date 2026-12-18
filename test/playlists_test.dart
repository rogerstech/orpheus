import 'package:flutter_test/flutter_test.dart';
import 'package:orpheus/models.dart';
import 'package:orpheus/services/playlists.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PlaylistStore.instance.reset();
  });

  const a = MediaItem(sourceId: 'nas1', path: 'Music/Album/01 One.flac');
  const b = MediaItem(sourceId: 'nas1', path: 'Music/Album/02 Two.flac');
  const local = MediaItem(path: '/Users/me/Music/three.mp3');

  test('save, reload, same name replaces (any case)', () async {
    final s = PlaylistStore.instance;
    await s.save('Road Trip', [a, b, local]);
    s.reset();
    await s.load();
    expect(s.playlists.single.name, 'Road Trip');
    expect([for (final i in s.playlists.single.items) i.key], [a.key, b.key, local.key]);
    expect(s.playlists.single.items.last.isLocal, isTrue);

    await s.save('road trip ', [b]);
    expect(s.playlists.length, 1);
    expect(s.playlists.single.items.single.key, b.key);
  });

  test('rename, remove a song, delete', () async {
    final s = PlaylistStore.instance;
    final l = await s.save('Mix', [a, b]);
    await s.rename(l, 'Evening');
    expect(s.byName('evening')?.id, l.id);
    await s.removeSong(l, 0);
    expect(l.items.single.key, b.key);
    await s.delete(l);
    expect(s.playlists, isEmpty);
    s.reset();
    await s.load();
    expect(s.playlists, isEmpty);
  });
}
