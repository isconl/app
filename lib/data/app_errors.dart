/// BI26121241 (Sconl, 12 Dec 2026): "the app does display a very big banner error like session not found, i want these
/// errors instead of taking up a huge banner, to be bundled into the cloud icon, we can have it red for any such fatal
/// errors". Every inline error a view used to draw as a red panel reports here instead; the app bar's one cloud turns
/// red while any is open, and the sync sheet lists them with a Retry each.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

class AppError {
  AppError(this.message, this.retry) : at = DateTime.now();
  final String message;
  final VoidCallback? retry;
  final DateTime at;

  /// A session or sign-in failure: retrying will not help until he signs in again.
  bool get isSession => isSessionError(message);
}

/// True for the errors that mean the sign-in is gone (hub answers "session not found", 401, "unauthorized").
bool isSessionError(String message) {
  final m = message.toLowerCase();
  return m.contains('session') || m.contains('unauthor') || m.contains('401') || m.contains('sign in') || m.contains('signed out');
}

class AppErrors extends ChangeNotifier {
  AppErrors._();
  static final AppErrors instance = AppErrors._();

  final Map<Object, AppError> _open = {};

  /// Open errors, newest first, one per message (the same failure from five views shows once).
  List<AppError> get open {
    final seen = <String>{};
    final all = _open.values.toList()..sort((a, b) => b.at.compareTo(a.at));
    return [for (final e in all) if (seen.add(e.message)) e];
  }

  bool get any => _open.isNotEmpty;

  void report(Object owner, String message, {VoidCallback? retry}) {
    final had = _open[owner];
    if (had != null && had.message == message) {
      _open[owner] = AppError(message, retry);
      return;
    }
    _open[owner] = AppError(message, retry);
    _later();
  }

  void clear(Object owner) {
    if (_open.remove(owner) != null) _later();
  }

  /// Runs every retry (the sheet's Retry all); a view that then loads drops its own error.
  void retryAll() {
    for (final e in _open.values.toList()) {
      e.retry?.call();
    }
  }

  @visibleForTesting
  void reset() => _open.clear();

  bool _scheduled = false;
  void _later() {
    if (_scheduled) return;
    _scheduled = true;
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.idle) {
      _scheduled = false;
      notifyListeners();
      return;
    }
    binding.addPostFrameCallback((_) {
      _scheduled = false;
      notifyListeners();
    });
  }
}
