import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_player.dart';

import 'fakes.dart';

ConsoleTrack t(String id) => ConsoleTrack(id: id, title: id, uri: 'https://x/$id');

void main() {
  group('BI26112929 loop modes', () {
    test('the repeat button cycles off, all, one, shuffle, and is remembered', () async {
      final kv = MemoryKv();
      final p = ConsolePlayer(FakeAudio.new, kv);
      expect(p.repeat, LoopMode.off);
      await p.toggleRepeat();
      expect(p.repeat, LoopMode.all);
      await p.toggleRepeat();
      expect(p.repeat, LoopMode.one);
      await p.toggleRepeat();
      expect(p.repeat, LoopMode.shuffle);
      final again = ConsolePlayer(FakeAudio.new, kv);
      await again.restore();
      expect(again.repeat, LoopMode.shuffle);
      await p.toggleRepeat();
      expect(p.repeat, LoopMode.off);
    });

    test('an old snapshot with repeatAll true restores as repeat all', () async {
      final kv = MemoryKv()..data['console.player'] = jsonEncode({'queue': [], 'index': -1, 'repeatAll': true});
      final p = ConsolePlayer(FakeAudio.new, kv);
      await p.restore();
      expect(p.repeat, LoopMode.all);
    });

    test('repeat one replays the same track when it ends', () async {
      final audio = FakeAudio();
      final p = ConsolePlayer(() => audio, MemoryKv());
      await p.replaceQueue([t('a'), t('b')]);
      await p.toggleRepeat();
      await p.toggleRepeat(); // one
      audio.done.add(null);
      await pumpEventQueue();
      expect(p.current!.id, 'a');
      expect(audio.loaded, ['a', 'a']);
    });

    test('repeat off stops at the end of the queue; repeat all wraps', () async {
      final audio = FakeAudio();
      final p = ConsolePlayer(() => audio, MemoryKv());
      await p.replaceQueue([t('a'), t('b')], start: 1);
      audio.done.add(null);
      await pumpEventQueue();
      expect(p.current!.id, 'b');
      expect(audio.loaded, ['b']);
      await p.toggleRepeat(); // all
      audio.done.add(null);
      await pumpEventQueue();
      expect(p.current!.id, 'a');
    });

    test('shuffle never picks the same track twice running', () async {
      final audio = FakeAudio();
      final p = ConsolePlayer(() => audio, MemoryKv(), random: math.Random(7));
      await p.replaceQueue([t('a'), t('b'), t('c')]);
      for (var i = 0; i < 3; i++) {
        await p.toggleRepeat();
      }
      expect(p.repeat, LoopMode.shuffle);
      var last = p.current!.id;
      for (var i = 0; i < 20; i++) {
        await p.next();
        expect(p.current!.id, isNot(last));
        last = p.current!.id;
      }
    });
  });

  group('BI26112929 muted start and fade-in', () {
    test('a fresh player is muted: play sets volume 0 and stays there', () async {
      final audio = FakeAudio();
      final p = ConsolePlayer(() => audio, MemoryKv());
      expect(p.muted, isTrue);
      await p.replaceQueue([t('a')]);
      expect(audio.isPlaying, isTrue);
      expect(audio.volumes, everyElement(0.0));
    });

    test('unmuting brings the sound up; muting cuts it at once', () async {
      final audio = FakeAudio();
      final p = ConsolePlayer(() => audio, MemoryKv());
      await p.replaceQueue([t('a')]);
      await pumpEventQueue();
      await p.toggleMute();
      expect(p.muted, isFalse);
      expect(audio.volumes.last, 1.0);
      await p.toggleMute();
      expect(audio.volumes.last, 0.0);
    });

    test('start muted can be turned off and is remembered', () async {
      final kv = MemoryKv();
      final p = ConsolePlayer(FakeAudio.new, kv);
      await p.setStartMuted(false);
      final again = ConsolePlayer(FakeAudio.new, kv);
      await again.restore();
      expect(again.startMuted, isFalse);
      expect(again.muted, isFalse);
    });

    test('the fade rises from quiet to full, eased', () {
      final s = fadeInSteps(1, 20);
      expect(s.length, 20);
      expect(s.first, lessThan(0.01));
      expect(s.last, 1.0);
      for (var i = 1; i < s.length; i++) {
        expect(s[i], greaterThan(s[i - 1]));
      }
    });
  });
}
