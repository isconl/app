import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_player.dart';
import 'package:isconl/console/playlists.dart';
import 'package:isconl/data/hold_offline.dart';
import 'package:isconl/services/cycle_word.dart';
import 'package:isconl/util/cycle_theme.dart';

import 'fakes.dart';

ConsoleTrack t(String id) => ConsoleTrack(id: id, title: 'Track $id', uri: 'media:Music/$id.mp3');

void main() {
  group('PlaylistStore (BI26112902)', () {
    test('create, add, reorder, rename, delete, and it survives a reload', () async {
      final kv = MemoryKv();
      var n = 0;
      final s = PlaylistStore(kv, newId: () => 'p${n++}');
      final p = await s.create('  Focus  ');
      expect(p.name, 'Focus');
      expect(await s.add(p.id, t('a')), isTrue);
      expect(await s.add(p.id, t('b')), isTrue);
      expect(await s.add(p.id, t('a')), isFalse, reason: 'no duplicates');
      await s.reorder(p.id, 1, 0);
      expect(s.byId(p.id)!.tracks.map((x) => x.id), ['b', 'a']);
      await s.rename(p.id, 'Deep work');
      final again = PlaylistStore(kv);
      await again.load();
      expect(again.playlists.single.name, 'Deep work');
      expect(again.playlists.single.tracks.map((x) => x.id), ['b', 'a']);
      await again.delete(p.id);
      expect(again.playlists, isEmpty);
    });

    test('keep on phone announces the uris to keep', () async {
      final s = PlaylistStore(MemoryKv(), newId: () => 'x');
      Set<String>? kept;
      s.onKeepOfflineChanged = (u) => kept = u;
      final p = await s.create('Run', tracks: [t('a')]);
      expect(kept, isEmpty);
      await s.setKeepOffline(p.id, true);
      expect(kept, {'media:Music/a.mp3'});
    });
  });

  group('ConsolePlayer queue (BI26112902)', () {
    test('a playlist replaces the queue; next and previous move through it', () async {
      final audio = FakeAudio();
      final player = ConsolePlayer(() => audio, MemoryKv());
      final s = PlaylistStore(MemoryKv(), newId: () => 'p');
      final p = await s.create('Mix', tracks: [t('a'), t('b'), t('c')]);
      await playPlaylist(player, p, start: 1);
      expect(player.current!.id, 'b');
      expect(player.source, 'Mix');
      await player.next();
      expect(player.current!.id, 'c');
      expect(player.hasNext, isFalse);
      await player.previous();
      expect(player.current!.id, 'b');
      await player.toggleRepeat();
      await player.next();
      await player.next();
      expect(player.current!.id, 'a', reason: 'repeat wraps to the top');
      await player.clearQueue();
      expect(player.queue, isEmpty);
    });
  });

  group('HoldKeptIndex (BI26112904)', () {
    test('least recently used goes first, pinned never goes', () {
      final idx = HoldKeptIndex(capBytes: 100);
      idx.use('a', 40, pin: true);
      idx.use('b', 40);
      final dropped = idx.use('c', 40);
      expect(dropped, ['b']);
      expect(idx.entries.keys.toSet(), {'a', 'c'});
      final round = HoldKeptIndex.fromJson(idx.toJson(), capBytes: 100);
      expect(round.entries['a']!.pinned, isTrue);
    });
  });

  group('withCycleWord (BI26112909)', () {
    test('the app bar takes the word Compass resolved', () {
      expect(withCycleWord('Cycle 11 · Day 4 · Run', const CycleWord('Scale', CycleWordSource.compass)),
          'Cycle 11 · Day 4 · Scale');
      expect(withCycleWord('Cycle 11 · Day 4 · Run', null), 'Cycle 11 · Day 4 · Run');
      expect(withCycleWord('', const CycleWord('Scale', CycleWordSource.compass)), '');
    });
  });
}
