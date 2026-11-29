import 'package:flutter/material.dart';

import '../../api/client.dart';
import '../../app_scope.dart';
import '../../theme.dart';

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

/// Puts the banner above a tab's content.
Widget withTenantLink(String product, String probePath, Widget child) => Column(children: [
      TenantLinkBanner(product: product, probePath: probePath),
      Expanded(child: child),
    ]);
