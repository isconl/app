import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:slate_ui/slate_ui.dart' show RowSummary;

import '../../data/store.dart' show Snapshot, Store;
import '../../services/home_focus.dart';
import '../../services/slate_hub_client.dart';

/// BI26122353: a Home card that follows the clock. [onClock] runs once a minute while the card is up and when the app
/// comes back to the front, then the card is drawn again.
mixin ClockwiseCard<W extends StatefulWidget> on State<W> {
  Timer? _clock;
  late final AppLifecycleListener _life = AppLifecycleListener(onResume: _go);

  void onClock();

  void _go() {
    if (!mounted) return;
    onClock();
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => _go());
    _life; // starts listening
  }

  @override
  void dispose() {
    _clock?.cancel();
    _life.dispose();
    super.dispose();
  }
}

/// Where the revenue actions come from: tide's overview (the same copy the QTide space keeps), the money summary, and
/// slate's rows, first page of all and the two projects the money work lives in. Each is a snapshot kept on the phone.
class RevenueSources {
  RevenueSources._(this.tide, this.finance, this.rows);

  factory RevenueSources.of(Store store) => RevenueSources._(
        store.of('tideOverview30', '/api/tide/t/overview?days=30'),
        store.finance,
        [
          store.detail('slaterows', 'all', '/api/slate/rows'),
          for (final p in const ['sconl', 'wabba']) store.detail('slaterows', p, '/api/slate/rows?project=$p'),
        ],
      );

  final Snapshot tide, finance;
  final List<Snapshot> rows;
  List<Snapshot> get all => [tide, finance, ...rows];

  Future<void> hydrate() => Future.wait([for (final s in all) s.hydrate()]);

  /// Asks again for whatever is older than fifteen minutes; offline, each waits two minutes between tries.
  void ensureFresh() {
    for (final s in all) {
      s.ensureFresh(maxAge: const Duration(minutes: 15));
    }
  }

  Future<void> refresh() => Future.wait([for (final s in all) s.refresh()]);

  /// True once any source has answered on this phone.
  bool get known => tide.hasData || rows.any((r) => r.hasData);

  /// The oldest copy in use, so the card never claims to be newer than its stalest part.
  DateTime? get asOf {
    DateTime? at;
    for (final s in [tide, ...rows]) {
      final f = s.hasData ? s.fetchedAt : null;
      if (f != null && (at == null || f.isBefore(at))) at = f;
    }
    return at;
  }

  List<RowSummary> get openRows {
    final seen = <String>{};
    return [
      for (final s in rows)
        for (final r in HubSlateClient.parseRows(s.value))
          if (seen.add('${r.project}/${r.id}')) r,
    ];
  }

  List<RevenueAction> actions(DateTime now) => revenueActions(tide: tide.value, finance: finance.value, rows: openRows, now: now);
}
