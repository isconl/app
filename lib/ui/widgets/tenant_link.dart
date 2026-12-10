import 'package:flutter/material.dart';

import '../../api/client.dart';
import '../../app_scope.dart';
import '../../theme.dart';
import '../../data/outbox.dart' show OutboxService;

/// BI26112911: one line at the top of xSlate and QDeck saying plainly whether the view is reaching Sconl's own
/// tenant through hub, so an empty screen is never mistaken for an empty register. The app never holds a slate or
/// deck token; hub relays with its own least-privilege token for the tenant he is signed in to.
enum TenantLinkState { checking, connected, notConfigured, signedOut, unreachable, failed }

TenantLinkState tenantLinkStateOf(Object? error) {
  if (error == null) return TenantLinkState.connected;
  if (error is OfflineException) return TenantLinkState.unreachable;
  if (error is ApiException) {
    if (error.status == 503) return TenantLinkState.notConfigured;
    if (error.status == 401 || error.status == 403 || error.authSuspect) return TenantLinkState.signedOut;
  }
  return TenantLinkState.failed;
}

String tenantLinkText(String product, TenantLinkState s) => switch (s) {
      TenantLinkState.checking => 'Reaching your $product…',
      TenantLinkState.connected => 'Connected to your $product',
      TenantLinkState.notConfigured => 'hub has no $product link yet, so nothing can show',
      TenantLinkState.signedOut => 'Signed out of $product: sign in with QAce ID again',
      TenantLinkState.unreachable => 'Offline: showing what is kept on the phone',
      TenantLinkState.failed => 'Could not reach your $product just now',
    };

class TenantLinkBanner extends StatefulWidget {
  const TenantLinkBanner({super.key, required this.product, required this.probePath});
  final String product;
  final String probePath;

  @override
  State<TenantLinkBanner> createState() => _TenantLinkBannerState();
}

class _TenantLinkBannerState extends State<TenantLinkBanner> {
  TenantLinkState _state = TenantLinkState.checking;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _probe());
  }

  Future<void> _probe() async {
    if (!mounted) return;
    setState(() => _state = TenantLinkState.checking);
    Object? err;
    try {
      await AppScope.of(context).api.getJson(widget.probePath, stored: false);
    } catch (e) {
      err = e;
    }
    if (mounted) setState(() => _state = tenantLinkStateOf(err));
  }

  @override
  Widget build(BuildContext context) {
    final ok = _state == TenantLinkState.connected;
    final color = switch (_state) {
      TenantLinkState.connected => C.greenBright,
      TenantLinkState.checking || TenantLinkState.unreachable => C.text3,
      _ => C.amber,
    };
    return InkWell(
      key: const Key('tenant-link'),
      onTap: ok ? null : _probe,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Row(children: [
          Icon(ok ? Icons.link_rounded : Icons.link_off_rounded, size: 14, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(tenantLinkText(widget.product, _state),
                style: T.tiny.copyWith(color: color), overflow: TextOverflow.ellipsis),
          ),
          if (!ok && _state != TenantLinkState.checking)
            Text('Retry', style: T.tiny.copyWith(color: C.text3)),
        ]),
      ),
    );
  }
}

/// Puts the banner above a tab's content. With [confirmPrefix] and [confirm], writes made offline under that path
/// that the server refused for want of a fresh passkey get a "confirm and send" line (BI26112928).
Widget withTenantLink(String product, String probePath, Widget child,
        {String? confirmPrefix, Future<bool> Function(String summary)? confirm}) =>
    Column(children: [
      TenantLinkBanner(product: product, probePath: probePath),
      if (confirmPrefix != null && confirm != null) QueuedConfirmBanner(pathPrefix: confirmPrefix, confirm: confirm),
      Expanded(child: child),
    ]);

/// BI26112928: "N changes made offline need your passkey · Confirm and send".
class QueuedConfirmBanner extends StatefulWidget {
  const QueuedConfirmBanner({super.key, required this.pathPrefix, required this.confirm});
  final String pathPrefix;
  final Future<bool> Function(String summary) confirm;
  @override
  State<QueuedConfirmBanner> createState() => _QueuedConfirmBannerState();
}

class _QueuedConfirmBannerState extends State<QueuedConfirmBanner> {
  List<int> _ids = const [];
  bool _busy = false;
  OutboxService? _outbox;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_outbox != null) return;
    _outbox = AppScope.maybeOf(context)?.outbox;
    _outbox?.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _outbox?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final o = _outbox;
    if (o == null) return;
    try {
      final rows = await o.waitingForConfirm(widget.pathPrefix);
      if (mounted) setState(() => _ids = [for (final r in rows) r['id'] as int]);
    } catch (_) {}
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final ok = await widget.confirm('Send ${_ids.length} changes made offline');
      if (ok) await _outbox?.resend(_ids);
    } catch (_) {}
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_ids.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('queued-confirm'),
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(color: C.amberBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.amber.withValues(alpha: 0.4))),
      child: Row(children: [
        const Icon(Icons.cloud_upload_rounded, size: 16, color: C.amber),
        const SizedBox(width: 8),
        Expanded(
          child: Text('${_ids.length} ${_ids.length == 1 ? 'change' : 'changes'} made offline need your passkey',
              style: T.small.copyWith(color: C.text)),
        ),
        TextButton(onPressed: _busy ? null : _send, child: Text(_busy ? 'Sending' : 'Confirm and send')),
      ]),
    );
  }
}
