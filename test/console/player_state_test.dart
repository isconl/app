// 5 Dec 2026 (Sconl): the player's buttons say what is true, and next and previous really move.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/console/console_player.dart';
import 'package:isconl/ui/note_spot.dart';

import 'fakes.dart';

ConsoleTrack t(String id) => ConsoleTrack(id: id, title: id, uri: 'https://x/$id');

/// A backend whose loads finish only when told, and fail when a newer load interrupts them (as just_audio does).
class SlowAudio extends FakeAudio {
  final List<Completer<Duration?>> pending = [];

  @override
  Future<Duration?> load(ConsoleTrack track) {
    for (final c in pending) {
      if (!c.isCompleted) c.completeError(StateError('Loading interrupted'));
    }
    final c = Completer<Duration?>();
    pending.add(c);
    loaded.add(track.id);
    return c.future;
  }
}

void main() {
  test('a fast next, next leaves no error and lands on the last one asked for', () async {
    final audio = SlowAudio();
    final p = ConsolePlayer(() => audio, MemoryKv());
    p.queue.addAll([t('a'), t('b'), t('c')]);
    p.index = 0;
    final first = p.playAt(1);
    await Future<void>.delayed(Duration.zero);
    final second = p.playAt(2);
    await Future<void>.delayed(Duration.zero);
    audio.pending.last.complete(const Duration(minutes: 3));
    await Future.wait([first, second]);
    expect(p.error, isNull, reason: 'an interrupted load is not an error');
    expect(p.index, 2);
    expect(p.loading, isFalse);
    expect(p.duration, const Duration(minutes: 3));
  });

  test('previous moves to the item before, even well into a track', () async {
    final audio = FakeAudio();
    final p = ConsolePlayer(() => audio, MemoryKv());
    await p.replaceQueue([t('a'), t('b'), t('c')], start: 2);
    p.position = const Duration(minutes: 2);
    await p.previousItem();
    expect(p.current?.id, 'b');
  });

  test('a video in the queue never goes through the audio engine', () async {
    final audio = FakeAudio();
    final p = ConsolePlayer(() => audio, MemoryKv());
    await p.replaceQueue([t('a'), const ConsoleTrack(id: 'video:x.mp4', title: 'x', uri: 'x.mp4', video: true)]);
    final before = audio.loaded.length;
    await p.next();
    expect(p.onVideo, isTrue);
    expect(audio.loaded.length, before, reason: 'the card plays the video');
    expect(p.playing, isFalse);
  });

  test('a note spot reads as "Space: Three Words" and its place', () {
    const m = NoteSpot(space: 'iSpark', title: 'Module 00: Layers by permanence and more', course: 'c', file: 'f.md', anchor: 1);
    expect(m.heading, 'iSpark: Layers By Permanence');
    expect(m.place, 'Paragraph 02');
    const a = NoteSpot(space: 'iSignal', title: 'Life', where: 'Calendar · December');
    expect(a.storeCourse, 'app-notes');
    expect(a.storeFile, 'isignal.md');
    expect(a.place, 'Calendar · December');
  });
}
