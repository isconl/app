import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/client.dart';
import 'db.dart';
import 'module_ops.dart';

/// Queue of writes made while offline (or that failed in transit).
/// Drained FIFO on reconnect; the server then syncs the vault to OneDrive.
///
/// GATE-sensitive actions (approvals, Jira writes, deletes) are NEVER queued -
/// the constitution requires true server state for those, so callers must
/// check [SyncEngine.online] and refuse offline.
class OutboxService extends ChangeNotifier {
  OutboxService(this._db, this._api, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final AppDb _db;
  final ApiClient Function() _api;
  final DateTime Function() _now;

  /// BI26121235 (Sconl, 12 Dec 2026: "four stubborn sync items that never go away"): a write the server keeps saying
  /// it has no home for (404, or hub's "not running") waits this long for that part of iSconl to come back, then it is
  /// set aside with a note instead of sitting in the pending list for ever.
  static const keepWaiting = Duration(hours: 48);

  /// BI26121235: writes set aside, the server refused them for good. Shown in the Outbox with the reason, never
  /// counted as waiting, and still sendable by hand.
  int dropped = 0;

  /// Writes waiting to go. Refused ones are counted in [failed], not here.
  int pending = 0;

  /// BI26122684 (Sconl, 26 Dec 2026: the count "doesn't seem to clear upon everything syncing"): writes the server has
  /// already said it has no part running for. They stay in the queue and are tried on every sync, but they are not
  /// waiting on this phone, so they are never part of [pending] or the number on the cloud. The sync sheet names them.
  int held = 0;

  /// BI26111402: writes the server answered "no" to; shown in the Outbox, retried only by hand.
  int failed = 0;
  bool draining = false;
  String? lastError;

  /// BI26101204: retire and restore actions waiting in the queue or refused, by module id, for the pending badge.
  Map<String, ModuleOp> moduleOps = const {};

  Future<void> refreshCount() async {
    pending = await _db.pendingCount();
    try {
      held = await _db.heldCount(notRunningNote);
      pending = pending > held ? pending - held : 0;
    } catch (_) {
      held = 0;
    }
    try {
      failed = await _db.failedCount();
    } catch (_) {}
    try {
      dropped = await _db.droppedCount();
    } catch (_) {}
    try {
      moduleOps = moduleOpsFromOutbox(await _db.outboxHistory(limit: 200));
    } catch (_) {
      // A badge is a convenience; the queue itself is unaffected.
    }
    notifyListeners();
  }

  /// Queue a write for later delivery.
  Future<void> enqueue({
    required String path,
    required Map<String, dynamic> body,
    required String label,
    required String view,
  }) async {
    await _db.enqueue(method: 'POST', path: path, body: body, label: label, view: view);
    await refreshCount();
  }

  /// Deliver everything pending. Returns the number delivered.
  Future<int> drain() async {
    if (draining) return 0;
    draining = true;
    try {
      await _db.retryFailedOnce('outbox_retry_failed_once_BI26111402');
      await _db.retryFailedOnce('outbox_retry_failed_once_BI26111590');
      // BI26121235: every refused write is weighed once more under the rules below, so the old ones leave the list.
      await _db.retryFailedOnce('outbox_retry_failed_once_BI26121235');
    } catch (_) {}
    lastError = null;
    notifyListeners();
    var delivered = 0;
    // BI26121392 (Sconl, 13 Dec 2026: "the mkdir offline ... just don't seem to sync"): a write waiting on a part of
    // iSconl the server does not run is set aside once it is past [keepWaiting], before the drain starts, so an
    // earlier stop in the pass (no answer from the tunnel) can never keep it on the list for ever.
    try {
      for (final item in await _db.pendingOutbox()) {
        final why = '${item['error'] ?? ''}';
        if (_tooOld(item) &&
            (why == notRunningNote || why.startsWith('Not Found') || why.contains('Not implemented'))) {
          await _db.markOutbox(
            item['id'] as int,
            'dropped',
            'set aside: that part of iSconl is not on the server. Nothing was saved there; send it again from here if it still matters.',
          );
        }
      }
    } catch (_) {}
    // BI26111590: one write the server cannot take must never hold up the rest. Before this, a 404 (hub's answer for
    // a part of iSconl not running on that server) read as "session expired" and stopped the whole drain at the
    // first item, so 500+ writes sat behind one forever. Now such an item is skipped (it stays pending for the next
    // pass) and the drain goes on. No answer at all (tunnel down) still stops the pass, keeping order.
    bool? sessionAlive;
    try {
      final items = await _db.pendingOutbox();
      for (final item in items) {
        final id = item['id'] as int;
        Map<String, dynamic> body;
        try {
          body = (jsonDecode(item['body'] as String) as Map).cast<String, dynamic>();
        } catch (_) {
          await _db.markOutbox(id, 'failed', 'corrupt payload');
          continue;
        }
        try {
          await _api().postJson(item['path'] as String, body, queueIfOffline: false);
          await _db.markOutbox(id, 'sent');
          delivered++;
        } on OfflineException {
          lastError = 'offline';
          break; // stop draining, keep order
        } on ApiException catch (e) {
          if (e.status == 404 || isNotRunningHere(e)) {
            // Is the session really dead? Ask once per pass; only /api/state can prove it.
            sessionAlive ??= await _sessionAlive();
            if (sessionAlive == false) {
              lastError = 'session expired';
              break;
            }
            // The session is fine: this part of iSconl is not on the server. Keep it waiting a while and go on; past
            // [keepWaiting] the server has had its chance and the write is set aside (BI26121235).
            if (_tooOld(item)) {
              await _db.markOutbox(id, 'dropped', setAsideNote(e));
            } else {
              await _db.markOutbox(id, 'pending', notRunningNote);
            }
            continue;
          }
          if (e.transient) {
            // No answer from the server (tunnel, timeout, rate limit): it stays pending, in order, for the next pass.
            lastError = e.message;
            await _db.markOutbox(id, 'pending', e.message);
            break;
          }
          // The server answered no. A refusal that waits on Sconl (a fresh passkey) stays failed for the "confirm and
          // send" line; any other no is final, so the write is set aside with the reason (BI26121235) and the rest go on.
          if (needsConfirm(e.message)) {
            await _db.markOutbox(id, 'failed', e.message);
          } else {
            await _db.markOutbox(id, 'dropped', setAsideNote(e));
          }
        } catch (e) {
          // Not an answer at all (a socket error): the same as offline.
          lastError = '$e';
          await _db.markOutbox(id, 'pending', '$e');
          break;
        }
      }
      await _db.pruneSentOutbox();
    } finally {
      draining = false;
      await refreshCount();
    }
    return delivered;
  }

  /// BI26111590: the note on a write whose part of iSconl is not running on the server; it goes when that part is back.
  static const notRunningNote = 'waiting: that part of iSconl is not running on the server';

  /// Hub answers 503 {unavailable: true} for a write to an engine it does not run (hub 0.5.145+).
  static bool isNotRunningHere(ApiException e) => e.status == 503 && e.message.toLowerCase().contains('not running');

  bool _tooOld(Map<String, dynamic> item) {
    final at = item['created_at'];
    if (at is! int) return false;
    return _now().difference(DateTime.fromMillisecondsSinceEpoch(at)) > keepWaiting;
  }

  /// A refusal that is waiting on Sconl to confirm it is him, not a final no.
  static bool needsConfirm(String message) => _confirmRe.hasMatch(message);
  static final _confirmRe = RegExp(r'confirm it is you|step.?up', caseSensitive: false);

  /// The note a set-aside write carries in the Outbox: what the server said, and that nothing was saved there.
  static String setAsideNote(ApiException e) {
    final why = e.status == 404 || e.status == 501
        ? 'the server has no place for this'
        : isNotRunningHere(e)
        ? 'that part of iSconl is not running on the server'
        : e.message;
    return 'set aside: $why. Nothing was saved there; send it again from here if it still matters.';
  }

  Future<bool> _sessionAlive() async {
    try {
      await _api().getJson('/api/state');
      return true;
    } on ApiException catch (e) {
      return !(e.status == 404 || e.status == 401);
    } catch (_) {
      return true; // no answer is not proof of a dead session
    }
  }

  Future<List<Map<String, dynamic>>> history() => _db.outboxHistory();

  Future<void> retry(int id) async {
    await _db.markOutbox(id, 'pending');
    await refreshCount();
  }

  /// BI26112928: writes that reached the server after an offline spell but were refused for want of a fresh
  /// passkey (hub's step_up_required), for the "confirm and send" line in the view that made them.
  Future<List<Map<String, dynamic>>> waitingForConfirm(String pathPrefix) async {
    final all = await _db.outboxHistory(limit: 200);
    return [
      for (final r in all)
        if (r['status'] == 'failed' &&
            '${r['path']}'.startsWith(pathPrefix) &&
            needsConfirm('${r['error'] ?? r['note'] ?? ''}'))
          r,
    ];
  }

  /// Puts [ids] back in line and sends them now.
  Future<int> resend(List<int> ids) async {
    for (final id in ids) {
      await _db.markOutbox(id, 'pending');
    }
    await refreshCount();
    return drain();
  }

  Future<void> discard(int id) async {
    await _db.deleteOutbox(id);
    await refreshCount();
  }
}
