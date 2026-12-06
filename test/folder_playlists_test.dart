import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_player.dart';
import 'package:isconl/console/playlists.dart';
import 'package:isconl/data/audio_library.dart';

import 'console/fakes.dart';

LibraryTrack t(String path) => LibraryTrack(path: path, title: path.split('/').last, bytes: 1);

void main() {
  test('BI26120614: tracks group by their folder under the pull, loose tracks do not make a playlist', () {
    final g = tracksByFolder([
      t('music-library-media/Music/Mixes/mix-gospel/a.mp3'),
      t('music-library-media/Music/Mixes/mix-gospel/b.mp3'),
      t('music-library-media/Music/Playlists/hozier/c.mp3'),
      t('music-library-media/Music/Singles/d.mp3'),
      t('music-library/music-all-20261121/e.mp3'),
    ]);
    expect(g.keys.toSet(), {'Mixes/mix-gospel', 'Playlists/hozier', 'Singles'});
    expect(g['Mixes/mix-gospel']!.length, 2);
  });

  test('folder names read as playlist names', () {
    expect(folderPlaylistName('Playlists/lewis-capaldi'), 'Lewis Capaldi');
    expect(folderPlaylistName('Mixes/mix-gospel'), 'Gospel Mix');
    expect(folderPlaylistName('Playlists/choir-sda'), 'Choir SDA');
    expect(folderPlaylistName('Singles'), 'Singles');
  });

  test('syncFolders makes kept-on-phone playlists, updates their tracks, and leaves his own alone', () async {
    final store = PlaylistStore(MemoryKv());
    await store.load();
    final mine = await store.create('My own');
    PlaylistStore.folderName = folderPlaylistName;
    ConsoleTrack c(String id) => ConsoleTrack(id: id, title: id, uri: 'media:$id');
    expect(await store.syncFolders({'Playlists/hozier': [c('a'), c('b')]}), 1);
    final p = store.byId('folder:Playlists/hozier')!;
    expect(p.name, 'Hozier');
    expect(p.keepOffline, isTrue);
    expect(store.keepOfflineUris, {'media:a', 'media:b'});
    await store.rename(p.id, 'Hozier, evenings');
    expect(await store.syncFolders({'Playlists/hozier': [c('a'), c('b'), c('x')]}), 1);
    expect(store.byId(p.id)!.tracks.length, 3);
    expect(store.byId(p.id)!.name, 'Hozier, evenings', reason: 'a rename is kept');
    expect(await store.syncFolders({'Playlists/hozier': [c('a'), c('b'), c('x')]}), 0);
    expect(store.byId(mine.id), isNotNull);
  });
}
