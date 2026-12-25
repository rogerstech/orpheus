import 'package:flutter_test/flutter_test.dart';
import 'package:orpheus/models.dart';
import 'package:orpheus/services/nas_path.dart';
import 'package:orpheus/services/playlists.dart';
import 'package:orpheus/services/sources.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> withSources(List<Map<String, String>> sources) async {
    SharedPreferences.setMockInitialValues({
      'sources.v1':
          '[${sources.map((s) => '{"id":"${s['id']}","name":"${s['id']}","host":"${s['host']}","share":"${s['share']}"}').join(',')}]',
    });
    await SourceStore.instance.load();
    PlaylistStore.instance.reset();
  }

  tearDown(() => NasPath.mounts = const []);

  group('parsers', () {
    test('net use', () {
      const out = 'New connections will be remembered.\r\n\r\n'
          'Status       Local     Remote                    Network\r\n'
          '-------------------------------------------------------------------------------\r\n'
          'OK           M:        \\\\10.10.0.160\\music       Microsoft Windows Network\r\n'
          'Unavailable  W:        \\\\ROGERSMEDIA\\Work\\Scans  Microsoft Windows Network\r\n'
          'The command completed successfully.\r\n';
      final m = NasPath.parseNetUse(out);
      expect(m.map((x) => x.toString()), ['//10.10.0.160/music/ -> M:', '//ROGERSMEDIA/Work/Scans -> W:']);
    });

    test('registry', () {
      const out = '\r\nHKEY_CURRENT_USER\\Network\\M\r\n'
          '    RemotePath    REG_SZ    \\\\10.10.0.160\\music\r\n'
          '    UserName    REG_SZ    arogers\r\n';
      expect(NasPath.parseRegNetwork(out).single.toString(), '//10.10.0.160/music/ -> M:');
    });

    test('/proc/mounts', () {
      const out = '/dev/nvme0n1p2 / ext4 rw 0 0\n'
          '//10.10.0.160/music /mnt/nas/music cifs rw,vers=2.1 0 0\n'
          '//10.10.0.160/Work/My\\040Stuff /mnt/my\\040stuff smb3 rw 0 0\n'
          'systemd-1 /mnt/nas/video autofs rw 0 0\n';
      expect(NasPath.parseProcMounts(out).map((x) => x.toString()),
          ['//10.10.0.160/music/ -> /mnt/nas/music', '//10.10.0.160/Work/My Stuff -> /mnt/my stuff']);
    });

    test('macOS mount', () {
      const out = '/dev/disk3s1s1 on / (apfs, sealed, local, read-only, journaled)\n'
          '//arogers@10.10.0.160/music on /Volumes/music (smbfs, nodev, nosuid, mounted by adam)\n'
          '//arogers@10.10.0.160/Sleep%20Token on /Volumes/Sleep Token (smbfs, nodev)\n';
      expect(NasPath.parseMacMount(out).map((x) => x.toString()),
          ['//10.10.0.160/music/ -> /Volumes/music', '//10.10.0.160/Sleep Token/ -> /Volumes/Sleep Token']);
    });
  });

  group('resolve / toLocal', () {
    setUp(() => NasPath.mounts = const [
          NasMount(host: '10.10.0.160', share: 'music', local: 'M:'),
          NasMount(host: '10.10.0.160', share: 'music', local: '/mnt/nas/music'),
          NasMount(host: '10.10.0.160', share: 'Work', root: 'Scans', local: '/mnt/scans'),
        ]);

    test('mapped drive and mount become NAS paths', () {
      expect(NasPath.resolve(r'M:\Music\Sleep Token\Sundowning\002 - The Offering.mp3'),
          (host: '10.10.0.160', share: 'music', path: 'Music/Sleep Token/Sundowning/002 - The Offering.mp3'));
      expect(NasPath.resolve('/mnt/nas/music/Music/a.mp3'), (host: '10.10.0.160', share: 'music', path: 'Music/a.mp3'));
      expect(NasPath.resolve('/mnt/scans/x.pdf'), (host: '10.10.0.160', share: 'Work', path: 'Scans/x.pdf'));
      expect(NasPath.resolve(r'\\10.10.0.160\music\Music\b.mp3'), (host: '10.10.0.160', share: 'music', path: 'Music/b.mp3'));
      expect(NasPath.resolve('/home/adam/Music/c.mp3'), isNull);
      expect(NasPath.resolve('/mnt/nas/musicals/c.mp3'), isNull); // prefix of a folder name only
    });

    test('NAS path back to this device', () {
      NasPath.mounts = const [NasMount(host: '10.10.0.160', share: 'music', local: '/mnt/nas/music')];
      expect(NasPath.toLocal('10.10.0.160', 'MUSIC', 'Music/a.mp3'), '/mnt/nas/music/Music/a.mp3');
      expect(NasPath.toLocal('10.10.0.160', 'video', 'a.mkv'), isNull);
    });
  });

  group('playlists always save NAS paths', () {
    test('a song from a mapped drive saves as host + share + path', () async {
      await withSources([]);
      NasPath.mounts = const [NasMount(host: '10.10.0.160', share: 'music', local: 'M:')];
      expect(PlaylistStore.refOf(const MediaItem(path: r'M:\Music\Sleep Token\a.mp3')),
          {'h': '10.10.0.160', 'sh': 'music', 'p': 'Music/Sleep Token/a.mp3'});
      expect(PlaylistStore.refOf(const MediaItem(path: r'C:\Users\me\b.mp3')), {'l': r'C:\Users\me\b.mp3'});
    });

    test('an old drive-letter entry plays here through the added share', () async {
      await withSources([{'id': 'lin1', 'host': '10.10.0.160', 'share': 'music'}]);
      NasPath.mounts = const [NasMount(host: '10.10.0.160', share: 'music', local: 'M:')];
      final i = PlaylistStore.itemOf({'l': r'M:\Music\Sleep Token\a.mp3'});
      expect(i.sourceId, 'lin1');
      expect(i.path, 'Music/Sleep Token/a.mp3');
    });

    test('a NAS entry plays through a mount when the share is not added', () async {
      await withSources([]);
      NasPath.mounts = const [NasMount(host: '10.10.0.160', share: 'music', local: '/mnt/nas/music')];
      final i = PlaylistStore.itemOf({'h': '10.10.0.160', 'sh': 'music', 'p': 'Music/a.mp3'});
      expect(i.sourceId, isNull);
      expect(i.path, '/mnt/nas/music/Music/a.mp3');
      // and it saves back in NAS form
      expect(PlaylistStore.refOf(i), {'h': '10.10.0.160', 'sh': 'music', 'p': 'Music/a.mp3'});
    });

    test('converting old entries marks the playlist changed so it spreads', () async {
      await withSources([]);
      NasPath.mounts = const [NasMount(host: '10.10.0.160', share: 'music', local: 'M:')];
      final l = PlaylistStore.decode({
        'id': 'x',
        'name': 'ST',
        'updated': '2026-12-24T23:43:18Z',
        'items': [
          {'l': r'M:\Music\a.mp3'}
        ],
      });
      expect(l.updated.isAfter(DateTime.utc(2026, 12, 25)), isTrue);
    });
  });
}
