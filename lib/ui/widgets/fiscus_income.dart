/// BI26121390: QFloat's income by stream and product, from fiscus (ledger canon 13 Dec 2026, section 3 step 6).
///
/// Reads hub `GET /api/fiscus/income/summary`, a proxy of fiscus `/v1/income/summary`:
/// `{"currency": "KES", "period": "2026-12",
///   "streams": [{"id": "practice", "label": "Practice", "total": 12000,
///                "products": [{"id": "deck", "label": "Deck", "plans": 0, "support": 1500,
///                              "beta": {"seats": 14, "cap": 100}}]}],
///   "settlement": [{"id": "acc-till-head", "label": "Head office till", "balance": 3400}]}`.
/// Each settlement balance is shown beside the balance the SMS import states for the same account, when it has one.
/// Until fiscus answers, the card names the source and shows nothing invented.
library;

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/store.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import 'privacy_veil.dart';

double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

class IncomeProduct {
  IncomeProduct(this.id, this.label, this.plans, this.support, this.seats, this.cap);
  final String id, label;
  final double plans, support;
  final int? seats, cap;
}

class IncomeStream {
  IncomeStream(this.id, this.label, this.total, this.products);
  final String id, label;
  final double total;
  final List<IncomeProduct> products;

  /// Streams largest first; a stream's total is its own figure, or the sum of its products when fiscus leaves it out.
  static List<IncomeStream> listFrom(dynamic data) {
    final out = <IncomeStream>[];
    for (final s in fmt.lm(fmt.m(data)['streams'])) {
      final products = [
        for (final p in fmt.lm(s['products']))
          IncomeProduct(
            fmt.s(p['id']),
            fmt.s(p['label']).isEmpty ? fmt.s(p['id']) : fmt.s(p['label']),
            _n(p['plans']),
            _n(p['support']),
            fmt.m(p['beta'])['seats'] is num ? (fmt.m(p['beta'])['seats'] as num).toInt() : null,
            fmt.m(p['beta'])['cap'] is num ? (fmt.m(p['beta'])['cap'] as num).toInt() : null,
          ),
      ];
      final total = s['total'] == null ? products.fold<double>(0, (a, p) => a + p.plans + p.support) : _n(s['total']);
      out.add(IncomeStream(fmt.s(s['id']), fmt.s(s['label']).isEmpty ? fmt.s(s['id']) : fmt.s(s['label']), total, products));
    }
    out.sort((a, b) => b.total.compareTo(a.total));
    return out;
  }
}

class FiscusIncomeCard extends StatelessWidget {
  const FiscusIncomeCard({super.key, this.snapshot, this.accounts = const [], this.currency = 'KES'});

  /// Replaced in tests.
  final Snapshot? snapshot;

  /// The ledger's accounts (the SMS-stated balances), matched to fiscus's settlement accounts by id.
  final List<Map<String, dynamic>> accounts;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final snap = snapshot ?? AppScope.of(context).store.of('fiscusIncome', '/api/fiscus/income/summary');
    if (!snap.hasData && !snap.loading && !snap.notServed) snap.refresh();
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final data = fmt.m(snap.value);
        final cur = fmt.s(data['currency']).isEmpty ? currency : fmt.s(data['currency']);
        final streams = IncomeStream.listFrom(data);
        final settlement = fmt.lm(data['settlement']);
        return Container(
          key: const Key('fiscus-income'),
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('INCOME BY STREAM', style: T.tiny.copyWith(color: C.text3, letterSpacing: 0.6))),
              if (fmt.s(data['period']).isNotEmpty) Text(fmt.s(data['period']), style: T.tiny.copyWith(color: C.text3)),
            ]),
            const SizedBox(height: 10),
            if (streams.isEmpty && settlement.isEmpty)
              Text(
                snap.hasData
                    ? 'Nothing received this period yet.'
                    : 'Income by stream and product comes from fiscus once its summary is served. Nothing is shown until then.',
                key: const Key('fiscus-income-empty'),
                style: T.small.copyWith(color: C.text3),
              ),
            for (final s in streams) ...[
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Row(children: [
                  Expanded(child: Text(s.label, style: T.w600(T.body2))),
                  VeilText(fmt.money(s.total, currency: cur), style: T.mono),
                ]),
              ),
              for (final p in s.products)
                Padding(
                  key: Key('fiscus-product-${s.id}-${p.id}'),
                  padding: const EdgeInsets.only(left: 12, bottom: 4),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.label, style: T.small),
                        if (p.seats != null)
                          Text('beta ${p.seats} of ${p.cap ?? 100} seats', style: T.tiny.copyWith(color: C.text3)),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      if (p.plans > 0) VeilText('plans ${fmt.money(p.plans, currency: cur)}', style: T.monoSmall),
                      if (p.support > 0) VeilText('support ${fmt.money(p.support, currency: cur)}', style: T.monoSmall.copyWith(color: C.greenBright)),
                      if (p.plans == 0 && p.support == 0) Text('-', style: T.monoSmall.copyWith(color: C.text3)),
                    ]),
                  ]),
                ),
            ],
            if (settlement.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('WHERE IT SETTLED', style: T.tiny.copyWith(color: C.text3, letterSpacing: 0.6)),
              const SizedBox(height: 6),
              for (final a in settlement) _settlement(a, cur),
            ],
          ]),
        );
      },
    );
  }

  Widget _settlement(Map<String, dynamic> a, String cur) {
    final id = fmt.s(a['id']);
    final sms = accounts.where((x) => fmt.s(x['ID']) == id).firstOrNull;
    final posted = _n(a['balance']);
    final stated = sms == null ? null : _n(sms['BALANCE']);
    final off = stated != null && (stated - posted).abs() >= 1;
    return Padding(
      key: Key('fiscus-settlement-$id'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        Expanded(child: Text(fmt.s(a['label']).isEmpty ? id : fmt.s(a['label']), style: T.small)),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          VeilText(fmt.money(posted, currency: cur), style: T.monoSmall),
          if (stated != null)
            VeilText('SMS says ${fmt.money(stated, currency: cur)}', style: T.tiny.copyWith(color: off ? C.amber : C.text3)),
        ]),
      ]),
    );
  }
}
