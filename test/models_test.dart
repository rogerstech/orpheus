import 'package:flutter_test/flutter_test.dart';
import 'package:orpheus/models.dart';
import 'package:orpheus/services/smb_hub.dart';

void main() {
  test('media kinds by extension', () {
    expect(kindOf('Movie (2019).MKV'), MediaKind.video);
    expect(kindOf('01 - Song.flac'), MediaKind.audio);
    expect(kindOf('Movie.en.srt'), MediaKind.subtitle);
    expect(kindOf('cover.jpg'), MediaKind.image);
    expect(kindOf('notes.txt'), MediaKind.other);
  });

  test('items and keys', () {
    const i = MediaItem(sourceId: 'abc', path: 'Films/Alien/Alien.mkv');
    expect(i.title, 'Alien');
    expect(i.key, 'abc:Films/Alien/Alien.mkv');
    expect(const MediaItem(path: '/tmp/a.mp3').key, 'local:/tmp/a.mp3');
  });

  test('share path join', () {
    expect(SmbHub.join('', 'a'), 'a');
    expect(SmbHub.join('a/b', 'c'), 'a/b/c');
  });
}
