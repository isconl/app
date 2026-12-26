import 'package:flutter/foundation.dart';

import '../data/db.dart';

/// BI26122666: how long this phone takes to open the app, measured on the phone itself. Counted from the first line of
/// main() to the first picture on screen, and to the course library being in. The last [keep] opens stay on the phone.
class StartTimes extends ChangeNotifier {
  StartTimes._();
  @visibleForTesting
  StartTimes.fresh();
  static final StartTimes instance = StartTimes._();
  static const _key = 'start_times';
  static const keep = 20;

  final Stopwatch _watch = Stopwatch();
  int? firstScreenMs;
  int? libraryMs;

  /// Each open, newest last: {'screen': ms, 'library': ms}.
  List<Map<String, int>> opens = const [];

  void begin() => _watch
    ..reset()
    ..start();

  void firstScreen() {
    if (_watch.isRunning) firstScreenMs ??= _watch.elapsedMilliseconds;
  }

  Future<void> libraryIn(AppDb db) async {
    if (!_watch.isRunning || libraryMs != null) return;
    libraryMs = _watch.elapsedMilliseconds;
    _watch.stop();
    try {
      final v = (await db.getSnapshot(_key))?.$1;
      final before = [
        for (final e in v is List ? v : const [])
          if (e is Map && e['screen'] is int && e['library'] is int) {'screen': e['screen'] as int, 'library': e['library'] as int},
      ];
      final all = [...before, {'screen': firstScreenMs ?? libraryMs!, 'library': libraryMs!}];
      opens = all.length > keep ? all.sublist(all.length - keep) : all;
      await db.putSnapshot(_key, opens);
    } catch (_) {
      // Only a measurement: nothing depends on it.
    }
    notifyListeners();
  }

  static int median(Iterable<int> xs) {
    final s = xs.toList()..sort();
    return s.isEmpty ? 0 : s[s.length ~/ 2];
  }
}
