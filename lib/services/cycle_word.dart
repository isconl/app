import 'package:flutter/foundation.dart';

import '../api/client.dart';
import '../util/cycle_theme.dart';
import '../util/cycle_theme_bus.dart';
import '../util/equicycle.dart';

/// BI26112909: one source for today's cycle word. Compass (CycleMixCard) and the app bar both read it.
///
/// The server's `eqShort` used to carry its own word from a fixed rotation, so the app bar could say
/// "Dig" while Compass held "Scale". This resolves the word the way Compass does (resolveCycleWord:
/// the cycle's own word, then the word Compass holds from the two cycles before, then the rotation),
/// from the same /api/cycle-theme route, and reloads whenever Compass saves (CycleThemeBus).
class CycleWordService extends ValueNotifier<CycleWord?> {
  CycleWordService._() : super(null) {
    CycleThemeBus.instance.addListener(_reload);
    EquicycleYears.instance.addListener(_reload);
  }
  static final CycleWordService instance = CycleWordService._();

  ApiClient? _api;
  int _gen = 0;

  /// Called by the shell once the api exists; safe to call often.
  void attach(ApiClient api) {
    if (identical(_api, api) && value != null) return;
    _api = api;
    _reload();
  }

  Future<void> _reload() async {
    final api = _api;
    final p = EquicycleYears.instance.positionFor(DateTime.now());
    if (api == null || p == null) return;
    final gen = ++_gen;
    Future<String?> primary(int cycle) async {
      if (cycle < 1) return null;
      try {
        final res = await api.getJson('/api/cycle-theme?cycleKey=${eq2CycleKey(p.year, cycle)}');
        final mix = res is Map ? res['mix'] : null;
        // `theme` is the cycle's primary word too (cycle_mix.dart); a server without the mix still answers with it.
        final w = mix is Map ? mix['primary'] : (res is Map ? res['theme'] : null);
        return w is String && w.trim().isNotEmpty ? w.trim() : null;
      } catch (_) {
        return null;
      }
    }

    final words = await Future.wait([primary(p.cycle), primary(p.cycle - 1), primary(p.cycle - 2)]);
    if (gen != _gen) return;
    value = resolveCycleWord(cycleNum: p.cycle, own: words[0], held: words.sublist(1));
  }
}

/// The server's `Cycle 5 · Day 12 · Dig` with its trailing word replaced by the resolved one.
/// Unchanged when no word is resolved yet or the line has no word part.
String withCycleWord(String eqShort, CycleWord? word) {
  if (word == null || eqShort.isEmpty) return eqShort;
  final m = RegExp(r'^(Cycle\s+\d+\s*[·|]\s*Day\s+\d+\s*[·|]\s*)(.+?)\s*$').firstMatch(eqShort.trim());
  if (m == null) return eqShort;
  return '${m.group(1)}${word.word}';
}
