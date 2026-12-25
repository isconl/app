// BI26121512: hold's playlists in the player; "Keep on phone" stays his; the 2 GB default limit.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_mode.dart';
import 'package:isconl/console/console_player.dart';
import 'package:isconl/console/console_services.dart';
import 'package:isconl/console/playlists.dart';
import 'package:isconl/data/audio_library.dart';
import 'package:isconl/ui/widgets/playlist_views.dart';

import 'console/fakes.dart';

class _Mem implements ConsoleKeyValue {
  final m = <String, String>{};
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
  Future<void> delete(String key) async => m.remove(key);
}

const _manifest = {
  'playlists': [
    {
      'id': 'gospel', 'name': 'Gospel', 'folder': 'Audio/Music/Mixes/mix-gospel/',
      'tracks': [
        {'file': 'a.mp3', 'title': 'Morning', 'bytes': 1000},
        {'file': 'b.mp3', 'title': '', 'bytes': 2000},
      ],
    },
  ],
};

void main() {
  test('the manifest becomes playlists whose tracks play from hold by path', () {
    final p = holdPlaylistsFrom(_manifest).single;
    expect(p.id, 'hold:gospel');
    expect(p.fromHold, isTrue);
    expect(p.tracks.map((t) => t.uri), ['media:Audio/Music/Mixes/mix-gospel/a.mp3', 'media:Audio/Music/Mixes/mix-gospel/b.mp3']);
    expect(p.tracks[1].title, 'b.mp3');
    expect(holdPlaylistBytes(_manifest), {'hold:gospel': 3000});
  });

  test('a sync keeps his Keep on phone choice and his own playlists, and drops what hold dropped', () async {
    final s = PlaylistStore(_Mem());
    await s.load();
    await s.create('Mine');
    await s.syncHold(holdPlaylistsFrom(_manifest));
    await s.setKeepOffline('hold:gospel', true);
    Set<String>? kept;
    s.onKeepOfflineChanged = (u) => kept = u;
    await s.syncHold(holdPlaylistsFrom({
      'playlists': [
        {'id': 'gospel', 'name': 'Gospel mix', 'folder': 'F', 'tracks': [{'file': 'c.mp3'}]},
      ],
    }));
    final g = s.byId('hold:gospel')!;
    expect(g.name, 'Gospel mix');
    expect(g.keepOffline, isTrue);
    expect(kept, {'media:F/c.mp3'});
    await s.syncHold(const []);
    expect(s.byId('hold:gospel'), isNull);
    expect(s.playlists.map((p) => p.name), ['Mine']);
  });

  test('the offline limit defaults to 2 GB and is remembered', () async {
    expect(LibraryPlayback.defaultKeepCap, 2 * 1024 * 1024 * 1024);
    final kv = _Mem()..m[LibraryPlayback.keepCapKey] = '${5 * 1024 * 1024 * 1024}';
    final lib = LibraryPlayback(FakeLibrarySource(const {}), kv);
    expect(await lib.loadKeepCap(), 5 * 1024 * 1024 * 1024);
  });

  testWidgets('a hold playlist has its own page: every track, and Keep on phone', (t) async {
    final store = PlaylistStore(_Mem());
    final services = ConsoleServices.forTesting(
      mode: ConsoleModeController(MemoryKv()),
      player: ConsolePlayer(() => FakeAudio(), MemoryKv()),
      recorder: makeRecorder(mic: FakeMic(), clock: Clock(), kv: MemoryKv(), uploads: []),
      store: MemoryKv(),
      playlists: store,
    );
    await store.load();
    await store.syncHold(holdPlaylistsFrom(_manifest));
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ListenableBuilder(listenable: store, builder: (_, _) => HoldPlaylistPage(playlist: store.byId('hold:gospel')!, services: services)),
        ),
      ),
    ));
    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('2 tracks'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('hold-keep')));
    await t.pumpAndSettle();
    expect(store.byId('hold:gospel')!.keepOffline, isTrue);
    expect(find.text('0 of 2 tracks on the phone'), findsOneWidget);
  });
}
