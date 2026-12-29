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

  /// BI26112932 (Sconl, 29 Nov 2026: "let it read from one source, the one set in compass"): the word is asked for
  /// exactly as Compass asks for it, today's cycle from `/api/calendar/eq` and the server-resolved mix from
  /// `/api/cycle-theme?...&resolve=1`, so a word queued or held in Compass shows in the app bar too. The local
  /// resolver below is only the offline fallback.
  Future<CycleWord?> _fromCompass(ApiClient api) async {
    try {
      final now = DateTime.now();
      final date = '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final eq = await api.getJson('/api/calendar/eq?date=$date');
      final key = compassCycleKey(eq);
      if (key == null) return null;
      final c = await api.getJson('/api/cycle-theme?cycleKey=${Uri.encodeQueryComponent(key)}&resolve=1');
      return compassWord(c);
    } catch (_) {
      return null;
    }
  }

  Future<void> _reload() async {
    final api = _api;
    if (api == null) return;
    final gen0 = ++_gen;
    final fromCompass = await _fromCompass(api);
    if (gen0 != _gen) return;
    if (fromCompass != null) {
      value = fromCompass;
      return;
    }
    await _reloadLocal(api);
  }

  Future<void> _reloadLocal(ApiClient api) async {
    final p = EquicycleYears.instance.positionFor(DateTime.now());
    if (p == null) return;
    final gen = _gen;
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

/// The `eq2:26-C05` key Compass uses, from a `/api/calendar/eq` answer. Null in the Stillweek or when unknown.
String? compassCycleKey(Object? eq) {
  if (eq is! Map || eq['stillweek'] == true) return null;
  final year = eq['year'], cycle = eq['cycle'];
  if (year is! num || cycle is! num) return null;
  return eq2CycleKey(year.toInt(), cycle.toInt());
}

/// The word Compass shows: the resolved mix's primary word (compass_home.dart's mix card), else `theme`.
CycleWord? compassWord(Object? res) {
  if (res is! Map) return null;
  final mix = res['mix'];
  final w = mix is Map ? mix['primary'] : res['theme'];
  if (w is! String || w.trim().isEmpty) return null;
  final source = '${res['source'] ?? ''}'.toLowerCase();
  return CycleWord(w.trim(), source.contains('rotation') || source.contains('default') ? CycleWordSource.rotation : CycleWordSource.compass);
}

/// The server's `Cycle 5 · Day 12 · Dig` with its trailing word replaced by the resolved one.
/// Unchanged when no word is resolved yet or the line has no word part.
String withCycleWord(String eqShort, CycleWord? word) {
  if (word == null || eqShort.isEmpty) return eqShort;
  final m = RegExp(r'^(Cycle\s+\d+\s*[·|]\s*Day\s+\d+\s*[·|]\s*)(.+?)\s*$').firstMatch(eqShort.trim());
  if (m == null) return eqShort;
  return '${m.group(1)}${word.word}';
}
