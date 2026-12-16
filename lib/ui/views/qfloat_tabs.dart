import 'package:flutter/material.dart';
import '../widgets/fiscus_income.dart';
import '../widgets/privacy_veil.dart';

import '../../api/client.dart';
import '../../data/ledger_data.dart';
import '../../services/ledger_tools.dart';
import '../../services/sms_ingest.dart';
import '../../services/to_sort.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/activity_timeline.dart';
import '../widgets/common.dart';
import '../widgets/ledger_visuals.dart';
import '../widgets/sms_import_status.dart';
import 'ledger_tools.dart';

/// BI26121105 (Sconl, 11 Dec 2026: "design and implement assets and activities views" in QFloat). Two destinations
/// that were empty slots on the QFloat rail:
///
///  * Assets: what he owns. Net worth on top, then where it sits (accounts by type as one bar), the accounts, the
///    things he owns (possessions, by category, with their value), and the ventures.
///  * Activity: what is moving. The SMS import with its live progress, bills due or overdue, income expected, open
///    findings from the statement reads, and the latest movements by day.
///
/// Every number comes from pulse through hub (finance summary, possessions, ventures, insights); nothing is computed
/// here that the server already states.

const _typePalette = [C.green, C.blue, C.cyan, C.violet, C.amber, C.text3];

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// Accounts grouped by TYPE, largest balance first (liabilities kept out: they are shown as a figure, not a share).
List<(String, double)> accountsByType(List<Map<String, dynamic>> accounts) {
  final m = <String, double>{};
  for (final a in accounts) {
    final bal = _num(a['BALANCE']);
    if (bal <= 0) continue;
    final t = fmt.s(a['TYPE']).isEmpty || fmt.s(a['TYPE']) == '-' ? 'Other' : fmt.s(a['TYPE']);
    m[t] = (m[t] ?? 0) + bal;
  }
  return m.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => b.$2.compareTo(a.$2));
}

/// Possessions grouped by category with each group's value, largest first.
List<(String, double, List<Possession>)> possessionsByCategory(List<Possession> items) {
  final m = <String, List<Possession>>{};
  for (final p in items) {
    (m[p.category.isEmpty ? 'Other' : p.category] ??= []).add(p);
  }
  final out = [
    for (final e in m.entries) (e.key, e.value.fold<double>(0, (s, p) => s + _num(p.value)), e.value),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  return out;
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title.toUpperCase(), style: T.tiny.copyWith(color: C.text3, letterSpacing: 0.6))),
          ?trailing,
        ]),
        const SizedBox(height: 10),
        child,
      ]),
    );
  }
}

class QFloatAssets extends StatefulWidget {
  const QFloatAssets({super.key, required this.fin, required this.api});
  final Map<String, dynamic> fin;
  final ApiClient api;

  @override
  State<QFloatAssets> createState() => _QFloatAssetsState();
}

class _QFloatAssetsState extends State<QFloatAssets> {
  late Future<List<Possession>> _possessions;
  late Future<List<Venture>> _ventures;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final l = HubLedgerApi(widget.api);
    _possessions = l.possessions().catchError((_) => <Possession>[]);
    _ventures = l.ventures().catchError((_) => <Venture>[]);
  }

  String get _cur => fmt.s(widget.fin['currency']).isEmpty ? 'KES' : fmt.s(widget.fin['currency']);

  Widget _hero() {
    final nw = fmt.m(widget.fin['netWorth']);
    final net = _num(nw['net']);
    return _Card(
      title: 'Net worth',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        VeilText(fmt.money(net, currency: _cur), key: const Key('assets-net'), style: T.headline.copyWith(color: net >= 0 ? C.green : C.amber)),
        const SizedBox(height: 6),
        VeilText('Assets ${fmt.money(nw['assets'], currency: _cur)} · owed ${fmt.money(nw['liabilities'], currency: _cur)}',
            style: T.monoSmall.copyWith(color: C.text3)),
      ]),
    );
  }

  Widget _composition(List<Map<String, dynamic>> accounts) {
    final rows = accountsByType(accounts);
    if (rows.isEmpty) return const SizedBox.shrink();
    final total = rows.fold<double>(0, (s, r) => s + r.$2);
    return _Card(
      title: 'Where it sits',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            child: Row(children: [
              for (var i = 0; i < rows.length; i++)
                Expanded(
                  flex: ((rows[i].$2 / total) * 1000).round().clamp(1, 1000),
                  child: ColoredBox(color: _typePalette[i % _typePalette.length]),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 14, runSpacing: 6, children: [
          for (var i = 0; i < rows.length; i++)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: _typePalette[i % _typePalette.length], shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text('${rows[i].$1} ${((rows[i].$2 / total) * 100).round()}%', style: T.tiny.copyWith(color: C.text2)),
            ]),
        ]),
      ]),
    );
  }

  Widget _accounts(List<Map<String, dynamic>> accounts) {
    if (accounts.isEmpty) return const SizedBox.shrink();
    return _Card(
      title: 'Accounts',
      // BI26121326: grouped as Banks (Checking, Savings), Mobile money, Cards, Business, Other.
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (group, subs) in groupAccounts(accounts)) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Text(group.toUpperCase(), key: Key('account-group-$group'), style: T.label.copyWith(color: C.text3, letterSpacing: 0.8, fontSize: 10)),
          ),
          for (final (sub, list) in subs) ...[
            if (sub.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 2, top: 2),
                child: Text(sub, style: T.tiny.copyWith(color: C.text3, fontWeight: FontWeight.w600)),
              ),
            for (final a in list) _accountRow(a),
          ],
        ],
      ]),
    );
  }

  Widget _accountRow(Map<String, dynamic> a) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Icon(_accountIcon(fmt.s(a['TYPE'])), size: 16, color: C.text3),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(fmt.s(a['NAME']), style: T.small),
                  if (fmt.s(a['TYPE']).isNotEmpty && fmt.s(a['TYPE']) != '-') Text(fmt.s(a['TYPE']), style: T.tiny.copyWith(color: C.text3)),
                ]),
              ),
              VeilText(fmt.money(a['BALANCE'], currency: fmt.s(a['CURRENCY']).isEmpty || fmt.s(a['CURRENCY']) == '-' ? _cur : fmt.s(a['CURRENCY'])),
                  style: T.mono.copyWith(color: _num(a['BALANCE']) < 0 ? C.amber : C.text)),
            ]),
          );

  static IconData _accountIcon(String type) {
    final t = type.toLowerCase();
    if (t.contains('mpesa') || t.contains('mobile')) return Icons.phone_android_rounded;
    if (t.contains('bank')) return Icons.account_balance_rounded;
    if (t.contains('cash')) return Icons.payments_rounded;
    if (t.contains('invest') || t.contains('sacco') || t.contains('mmf')) return Icons.trending_up_rounded;
    if (t.contains('loan') || t.contains('credit')) return Icons.credit_card_rounded;
    return Icons.account_balance_wallet_rounded;
  }

  Widget _owned() => FutureBuilder<List<Possession>>(
        future: _possessions,
        builder: (context, snap) {
          if (!snap.hasData) return const Padding(padding: EdgeInsets.all(18), child: Center(child: MiniSpinner()));
          final groups = possessionsByCategory(snap.data!);
          final total = groups.fold<double>(0, (s, g) => s + g.$2);
          return _Card(
            title: 'Things you own',
            trailing: VeilText(fmt.money(total, currency: _cur), style: T.monoSmall.copyWith(color: C.text2)),
            child: groups.isEmpty
                ? Text('Nothing recorded yet. Add what you own in Manage assets: devices, furniture, land, vehicles.', style: T.small.copyWith(color: C.text3))
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final g in groups)
                      Theme(
                        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          key: Key('assets-cat-${g.$1}'),
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(left: 8, bottom: 6),
                          title: Text('${g.$1} (${g.$3.length})', style: T.small),
                          trailing: VeilText(fmt.money(g.$2, currency: _cur), style: T.monoSmall),
                          children: [
                            for (final p in g.$3)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(children: [
                                  Expanded(
                                    child: Text(
                                      [p.item, if (p.condition.isNotEmpty) p.condition, if (p.location.isNotEmpty) p.location].join(' · '),
                                      style: T.small.copyWith(color: C.text2),
                                    ),
                                  ),
                                  VeilText(p.value.isEmpty ? '-' : fmt.money(_num(p.value), currency: _cur), style: T.monoSmall),
                                ]),
                              ),
                          ],
                        ),
                      ),
                  ]),
          );
        },
      );

  Widget _venturesCard() => FutureBuilder<List<Venture>>(
        future: _ventures,
        builder: (context, snap) {
          final items = snap.data ?? const <Venture>[];
          if (items.isEmpty) return const SizedBox.shrink();
          return _Card(
            title: 'Ventures',
            child: Column(children: [
              for (final v in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    const Icon(Icons.rocket_launch_rounded, size: 15, color: C.text3),
                    const SizedBox(width: 10),
                    Expanded(child: Text(v.name, style: T.small)),
                    Text([v.kind, v.category].where((x) => x.isNotEmpty).join(' · '), style: T.tiny.copyWith(color: C.text3)),
                  ]),
                ),
            ]),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final accounts = realAccounts(fmt.lm(widget.fin['accounts']));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      _hero(),
      _composition(accounts),
      _accounts(accounts),
      _owned(),
      _venturesCard(),
      Center(
        child: TextButton.icon(
          key: const Key('assets-manage'),
          icon: const Icon(Icons.tune_rounded, size: 16),
          label: const Text('Manage assets'),
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const LedgerToolsScreen()));
            if (mounted) setState(_load);
          },
        ),
      ),
      const SizedBox(height: 96),
    ]);
  }
}

class QFloatActivity extends StatefulWidget {
  const QFloatActivity({super.key, required this.fin, required this.api, required this.sms, required this.onImport, required this.onOpenTx, this.onPaste});
  final Map<String, dynamic> fin;
  final ApiClient api;
  final SmsIngest sms;
  final VoidCallback onImport;

  /// Paste an M-Pesa message by hand (it used to sit in the old qfloat dial).
  final VoidCallback? onPaste;
  final void Function(Tx) onOpenTx;

  @override
  State<QFloatActivity> createState() => _QFloatActivityState();
}

class _QFloatActivityState extends State<QFloatActivity> {
  late Future<List<Map<String, dynamic>>> _insights;

  @override
  void initState() {
    super.initState();
    _insights = widget.api
        .getJson('/api/finance/insights')
        .then((r) => fmt.lm(fmt.m(r)['insights']).where((i) => !['done', 'dismissed'].contains(fmt.s(i['STATUS']))).toList())
        .catchError((_) => <Map<String, dynamic>>[]);
  }

  String get _cur => fmt.s(widget.fin['currency']).isEmpty ? 'KES' : fmt.s(widget.fin['currency']);

  Widget _sms() => _Card(
        title: 'M-Pesa from SMS',
        trailing: ListenableBuilder(
          listenable: widget.sms,
          builder: (context, _) => TextButton(
            key: const Key('activity-sms-import'),
            onPressed: widget.sms.busy ? null : widget.onImport,
            child: Text(widget.sms.busy ? 'Importing' : (widget.sms.granted ? 'Import now' : 'Allow and import')),
          ),
        ),
        child: ListenableBuilder(
          listenable: widget.sms,
          builder: (context, _) {
            final s = widget.sms;
            final status = SmsImportStatus(sms: s);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                s.lastRun == null ? 'Not read on this phone yet.' : 'Last read ${fmt.ago(s.lastRun!.toIso8601String())} · ${s.imported} imported in all',
                style: T.small.copyWith(color: C.text3),
              ),
              const SizedBox(height: 8),
              status,
              // BI26121221: when Android refused, the steps to allow it, right here.
              if (!s.granted && s.refused) ...[const SizedBox(height: 8), SmsAllowGuide(sms: s)],
              if (widget.onPaste != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('activity-sms-paste'),
                    onPressed: widget.onPaste,
                    icon: const Icon(Icons.content_paste_rounded, size: 18),
                    label: const Text('Paste a message'),
                  ),
                ),
            ]);
          },
        ),
      );

  Widget _dues() {
    final rec = fmt.m(widget.fin['recurring']);
    final items = fmt.lm(rec['items']).where((i) => fmt.s(i['status']) == 'active' && i['paid'] != true).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return _Card(
      title: 'Bills due',
      trailing: (rec['overdue'] ?? 0) is num && (rec['overdue'] as num) > 0
          ? Text('${rec['overdue']} overdue', style: T.tiny.copyWith(color: C.amber))
          : null,
      child: Column(children: [
        for (final i in items.take(8))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Icon(i['overdue'] == true ? Icons.warning_amber_rounded : Icons.event_rounded, size: 15, color: i['overdue'] == true ? C.amber : C.text3),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(fmt.s(i['NAME']).isEmpty ? fmt.s(i['VENDOR']) : fmt.s(i['NAME']), style: T.small),
                  if (fmt.s(i['nextDue']).isNotEmpty) Text(ledgerDayLabel(fmt.s(i['nextDue'])), style: T.tiny.copyWith(color: C.text3)),
                ]),
              ),
              VeilText(fmt.money(i['amount'], currency: fmt.s(i['currency']).isEmpty ? _cur : fmt.s(i['currency'])), style: T.monoSmall),
            ]),
          ),
      ]),
    );
  }

  Widget _income() {
    final streams = fmt.lm(fmt.m(widget.fin['incomes'])['streams']).where((s) => (fmt.s(s['STATUS']).isEmpty ? 'active' : fmt.s(s['STATUS'])) == 'active').toList();
    if (streams.isEmpty) return const SizedBox.shrink();
    return _Card(
      title: 'Income expected',
      child: Column(children: [
        for (final s in streams)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Icon(_num(s['received']) > 0 ? Icons.check_circle_rounded : (s['overdue'] == true ? Icons.schedule_rounded : Icons.south_west_rounded),
                  size: 15, color: _num(s['received']) > 0 ? C.green : (s['overdue'] == true ? C.amber : C.text3)),
              const SizedBox(width: 10),
              Expanded(child: Text(fmt.s(s['NAME']).isEmpty ? fmt.s(s['SOURCE']) : fmt.s(s['NAME']), style: T.small)),
              VeilText(_num(s['received']) > 0 ? 'in ${fmt.money(s['received'], currency: _cur)}' : fmt.money(s['expected'], currency: _cur), style: T.monoSmall),
            ]),
          ),
      ]),
    );
  }

  Widget _findings() => FutureBuilder<List<Map<String, dynamic>>>(
        future: _insights,
        builder: (context, snap) {
          final items = snap.data ?? const <Map<String, dynamic>>[];
          if (items.isEmpty) return const SizedBox.shrink();
          Color sev(String s) => s == 'high' ? C.red : (s == 'medium' ? C.amber : C.text3);
          return _Card(
            title: 'Findings',
            child: Column(children: [
              for (final i in items.take(5))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(top: 5), child: Container(width: 7, height: 7, decoration: BoxDecoration(color: sev(fmt.s(i['SEVERITY'])), shape: BoxShape.circle))),
                    const SizedBox(width: 10),
                    Expanded(child: Text(fmt.s(i['TITLE']), style: T.small)),
                  ]),
                ),
            ]),
          );
        },
      );

  /// BI26121326: unclear movements, grouped by who they were with, each with the envelope his past choices point to.
  /// A sure guess sorts in one tap; any group can be sorted by hand. The change goes through the review resolve, so
  /// offline it waits in the outbox and the group leaves the list at once.
  final Set<String> _sorted = {};

  Widget _toSort() {
    final txs = <SortTx>[
      for (final t in fmt.lm(widget.fin['recent']).map(Tx.from))
        (vendor: t.vendor, description: t.description, type: t.type, category: t.category, amount: t.amount),
    ];
    final groups = toSortGroups(txs).where((g) => !_sorted.contains('${g.type}|${g.who}')).toList();
    if (groups.isEmpty) return const SizedBox.shrink();
    final sure = groups.where((g) => g.sure).toList();
    return _Card(
      title: 'To sort · ${groups.length}',
      trailing: sure.length > 1
          ? TextButton(
              key: const Key('to-sort-apply-sure'),
              onPressed: () async {
                for (final g in sure) {
                  await _apply(g, g.guess!.category, quiet: true);
                }
                if (mounted) toast(context, '${sure.length} groups sorted from your past choices');
              },
              child: Text('Sort ${sure.length} sure'),
            )
          : null,
      child: Column(key: const Key('to-sort'), children: [
        for (final g in groups.take(8))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Icon(g.type == 'income' ? Icons.south_west_rounded : Icons.north_east_rounded, size: 15, color: C.text3),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(g.who.isEmpty ? 'Unnamed' : g.who, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small),
                  VeilText('${g.count} · ${fmt.money(g.total, currency: _cur)}', style: T.tiny.copyWith(color: C.text3)),
                ]),
              ),
              if (g.guess != null)
                ActionChip(
                  key: Key('to-sort-guess-${g.who}'),
                  label: Text('${g.guess!.category} ${(g.guess!.confidence * 100).round()}%', style: T.tiny),
                  onPressed: () => _apply(g, g.guess!.category),
                ),
              IconButton(
                key: Key('to-sort-pick-${g.who}'),
                tooltip: 'Choose the envelope',
                icon: const Icon(Icons.label_outline_rounded, size: 18),
                onPressed: () => _pick(g),
              ),
            ]),
          ),
      ]),
    );
  }

  /// BI26121519 (Sconl, 15 Dec 2026: "for every transaction that is not categorised, give me the option to categorize
  /// through a popup, aesthetic and quick to fill out"): a pop-up card, the movement at the top, his likely envelope
  /// first and lit, every envelope one tap away as a chip.
  Future<void> _pick(ToSortGroup g) async {
    final guess = g.guess?.category;
    final cats = [if (guess != null) guess, for (final c in reviewCategories) if (c != guess) c];
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: C.panel,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 60),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: C.border)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            key: const Key('to-sort-popup'),
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: (g.type == 'income' ? C.green : C.amber).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(g.type == 'income' ? Icons.south_west_rounded : Icons.north_east_rounded,
                      size: 18, color: g.type == 'income' ? C.green : C.amber),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(g.who.isEmpty ? 'Unnamed' : g.who, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.title.copyWith(fontWeight: FontWeight.w700)),
                    VeilText('${g.count} movement${g.count == 1 ? '' : 's'} · ${fmt.money(g.total, currency: _cur)}', style: T.small.copyWith(color: C.text3)),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Text('WHICH ENVELOPE?', style: T.monoSmall.copyWith(fontSize: 10, color: C.text3, letterSpacing: 0.8)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final c in cats)
                  Material(
                    color: c == guess ? C.greenBg2 : C.surface,
                    shape: StadiumBorder(side: BorderSide(color: c == guess ? C.greenDim : C.border)),
                    child: InkWell(
                      key: Key('to-sort-cat-$c'),
                      customBorder: const StadiumBorder(),
                      onTap: () => Navigator.of(ctx).pop(c),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (c == guess) ...[const Icon(Icons.auto_awesome_rounded, size: 13, color: C.greenBright), const SizedBox(width: 6)],
                          Text(c, style: T.small.copyWith(color: c == guess ? C.greenBright : C.text, fontWeight: c == guess ? FontWeight.w700 : FontWeight.w500)),
                          if (c == guess && g.guess != null)
                            Text('  ${(g.guess!.confidence * 100).round()}%', style: T.tiny.copyWith(color: C.greenBright)),
                        ]),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Later'))),
            ]),
          ),
        ),
      ),
    );
    if (chosen != null) await _apply(g, chosen);
  }

  Future<void> _apply(ToSortGroup g, String category, {bool quiet = false}) async {
    setState(() => _sorted.add('${g.type}|${g.who}'));
    try {
      for (final from in g.categories.isEmpty ? [g.category] : g.categories) {
        await widget.api.postJson('/api/finance/review/resolve', {'vendor': g.vendor, 'category': from, 'newCategory': category});
      }
      if (!quiet && mounted) toast(context, '${g.who} sorted to $category');
    } on OfflineException {
      if (!quiet && mounted) toast(context, 'Sorted here; it goes to the ledger when the network is back');
    } catch (e) {
      if (mounted) {
        setState(() => _sorted.remove('${g.type}|${g.who}'));
        toast(context, 'Could not sort ${g.who}: $e', error: true);
      }
    }
  }

  Widget _recent() {
    final txs = [for (final t in fmt.lm(widget.fin['recent'])) Tx.from(t)];
    if (txs.isEmpty) return const SizedBox.shrink();
    // BI26121240: iSpark's Activity card over the money: a square a day for the last 13 weeks, darker the more moved.
    final weights = <DateTime, double>{};
    var nIn = 0, nOut = 0;
    for (final t in txs) {
      final d = DateTime.tryParse(t.date);
      if (d == null) continue;
      final k = DateTime(d.year, d.month, d.day);
      weights[k] = (weights[k] ?? 0) + 1;
      if (t.isIncome) nIn++;
      if (t.isExpense) nOut++;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: ActivityCard(
          key: const Key('qfloat-activity-summary'),
          title: 'Money activity',
          caption: '${txs.length} transaction${txs.length == 1 ? '' : 's'} on ${weights.length} day${weights.length == 1 ? '' : 's'} · $nIn in, $nOut out',
          child: ActivityHeatmap(weights: weights, today: DateTime.now(), weeks: 13),
        ),
      ),
      for (final day in groupTxByDay(txs)) ...[
        TxDayHeader(day: day, currency: _cur),
        Panel(
          padding: EdgeInsets.zero,
          margin: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(children: [
            for (var i = 0; i < day.items.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 62),
              TxTile(
                  tx: day.items[i],
                  accountName: [
                    for (final a in realAccounts(fmt.lm(widget.fin['accounts'])))
                      if (fmt.s(a['ID']) == day.items[i].accountId) '${fmt.s(a['INSTITUTION'])} ${fmt.s(a['NAME'])}'
                  ].join(),
                  onTap: () => widget.onOpenTx(day.items[i])),
            ],
          ]),
        ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      _sms(),
      _dues(),
      _income(),
      // BI26121390: income by stream and product from fiscus, and where it settled beside the SMS balances.
      FiscusIncomeCard(accounts: fmt.lm(widget.fin['accounts']), currency: _cur),
      _toSort(),
      _findings(),
      _recent(),
      const SizedBox(height: 96),
    ]);
  }
}
