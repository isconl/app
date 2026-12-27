import 'package:flutter/material.dart';
import 'privacy_veil.dart';

import '../../app_scope.dart';
import '../../services/account_register.dart';
import '../../services/ledger_tools.dart';
import '../../theme.dart';
import '../../features/spark/screens/learning_export_stub.dart' if (dart.library.io) '../../features/spark/screens/learning_export_native.dart' as export_impl;
import 'common.dart';
import 'entity_logo.dart';

LedgerApi _defaultApi(BuildContext context) => HubLedgerApi(AppScope.of(context).api);

String _err(Object e) => '$e'.replaceFirst('ApiException(0): ', '').replaceFirst('Exception: ', '');

/// One field of a small form.
class FieldSpec {
  const FieldSpec(this.id, this.label, {this.type = 'text', this.value = '', this.options = const [], this.hint = ''});
  final String id;
  final String label;

  /// text, number, date or select.
  final String type;
  final String value;
  final List<String> options;
  final String hint;
}

/// Asks for [fields] and returns what was typed, or null if cancelled. Nothing leaves the device here.
Future<Map<String, String>?> showFieldsDialog(BuildContext context, String title, List<FieldSpec> fields, {String confirm = 'Save'}) {
  final ctl = {for (final f in fields) f.id: TextEditingController(text: f.value)};
  final sel = {for (final f in fields) if (f.type == 'select') f.id: f.options.contains(f.value) ? f.value : (f.options.isEmpty ? '' : f.options.first)};
  return showDialog<Map<String, String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final f in fields) ...[
              const SizedBox(height: 8),
              Text(f.label, style: T.small),
              if (f.type == 'select')
                DropdownButton<String>(
                  key: Key('field-${f.id}'),
                  isExpanded: true,
                  value: sel[f.id],
                  items: [for (final o in f.options) DropdownMenuItem(value: o, child: Text(o))],
                  onChanged: (v) => setState(() => sel[f.id] = v ?? ''),
                )
              else
                TextField(
                  key: Key('field-${f.id}'),
                  controller: ctl[f.id],
                  keyboardType: f.type == 'number' ? const TextInputType.numberWithOptions(decimal: true) : (f.type == 'date' ? TextInputType.datetime : TextInputType.text),
                  decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), hintText: f.type == 'date' ? 'YYYY-MM-DD' : null, helperText: f.hint.isEmpty ? null : f.hint),
                ),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            key: const Key('dialog-save'),
            onPressed: () => Navigator.pop(ctx, {for (final f in fields) f.id: (f.type == 'select' ? sel[f.id] ?? '' : ctl[f.id]!.text.trim())}),
            child: Text(confirm),
          ),
        ],
      ),
    ),
  );
}

Future<bool> _confirm(BuildContext context, String title, String body, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: C.red), onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
        ],
      ),
    ) ==
    true;

String money(double v, String cur) => '$cur ${v.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',')}';

/// Shared state for a tab that loads, shows a message and reloads after a write.
mixin _Loads<W extends StatefulWidget> on State<W> {
  String? message;
  bool busy = false;

  Future<void> run(Future<String?> Function() job) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final m = await job();
      if (mounted && m != null) setState(() => message = m);
    } catch (e) {
      if (mounted) setState(() => message = _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget msg() => message == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(message!, key: const Key('ledger-message'), style: T.small));
}

// ----------------------------------------------------------- accounts and goals

class AccountsTab extends StatefulWidget {
  const AccountsTab({super.key, this.api});
  final LedgerApi? api;

  @override
  State<AccountsTab> createState() => _AccountsTabState();
}

class _AccountsTabState extends State<AccountsTab> with _Loads<AccountsTab> {
  LedgerApi get _api => widget.api ?? _defaultApi(context);
  LedgerSummary? _s;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final s = await _api.summary();
      if (mounted) setState(() => _s = s);
    } catch (e) {
      if (mounted) setState(() => message = _err(e));
    }
  }

  /// BI26121238: the accounts register. One form adds or edits an account with what the SMS reader needs to place
  /// a message on it: kind, bank, the last four digits, the currency or currencies (a multicurrency card is one
  /// account per currency), personal or business, and the opening balance with the day it was true.
  Future<void> _add() => _edit(null);

  Future<void> _edit(LedgerAccount? a) async {
    final r = a == null ? null : registerEntryOf(a);
    final today = DateTime.now().toIso8601String().substring(0, 10);
    String sims = '';
    try {
      final found = AppScope.of(context).sms.accounts.where((x) => x.sim != null && x.id.startsWith('acc-mpesa'));
      sims = found.map((x) => 'SIM ${x.sim}${x.balance == null ? '' : ' (last balance ${x.balance!.toStringAsFixed(2)})'}').join(', ');
    } catch (_) {}
    final v = await showFieldsDialog(context, a == null ? 'Add account' : 'Edit ${a.name}', [
      FieldSpec('name', 'Account name', value: r?.name.replaceAll(RegExp(r' \([A-Z]{3}\)$'), '') ?? a?.name ?? ''),
      FieldSpec('type', 'Kind', type: 'select', value: r?.kind ?? (a == null || a.type.isEmpty ? 'bank' : (accountTypes.contains(a.type) ? a.type : 'bank')), options: accountTypes,
          hint: 'A card is its own kind. Debts subtract from net worth: enter what is owed as a positive number.'),
      FieldSpec('institution', 'Bank or provider', value: r?.institution ?? a?.institution ?? '', hint: 'As the SMS sender names it, for example the bank\'s short name, or Safaricom for M-Pesa.'),
      FieldSpec('last4', 'Last 4 digits', value: r?.last4 ?? '', hint: 'Of the account or card, or of the phone number for an M-Pesa line. Only four digits are kept.'),
      FieldSpec('currencies', 'Currency or currencies', value: r?.currency ?? 'KES', hint: 'One code, or several for a multicurrency card: USD,KES'),
      FieldSpec('owner', 'Owner', type: 'select', value: (r?.business ?? false) ? 'business' : 'personal', options: const ['personal', 'business']),
      FieldSpec('opening', 'Opening balance', value: r == null ? (a?.balance ?? '0') : r.opening.toStringAsFixed(2),
          hint: 'For several currencies, one per currency: USD 10.00, KES 50.00'),
      FieldSpec('asof', 'Balance as of', type: 'date', value: r?.asOf.isNotEmpty == true ? r!.asOf : today),
      FieldSpec('linked', 'Debit card draws on', type: 'select', value: _linkedName(r?.linked ?? ''),
          options: ['-', for (final x in _s?.accounts ?? const <LedgerAccount>[]) if (x.id != a?.id && x.type != 'card') x.name],
          hint: 'For a debit card only: the account its charges come out of. Leave as - for a prepaid card, which holds its own balance.'),
      if ((r?.kind ?? '') == 'mobile-money' || a == null)
        FieldSpec('sim', 'M-Pesa line (SIM)', value: r?.sim ?? '', hint: sims.isEmpty ? 'Filled in after the first SMS import when the phone has two lines.' : 'Lines seen: $sims'),
    ]);
    if (v == null) return;
    if ((v['name'] ?? '').isEmpty) {
      setState(() => message = 'A name would help.');
      return;
    }
    final currencies = (v['currencies'] ?? 'KES').split(RegExp(r'[,\s/]+')).where((c) => c.isNotEmpty).toList();
    final openings = parseOpenings(v['opening'] ?? '0', currencies);
    final entries = registerEntriesFromForm(
      name: v['name']!,
      kind: v['type'] ?? 'bank',
      institution: v['institution'] ?? '',
      last4: v['last4'] ?? '',
      currencies: currencies,
      business: v['owner'] == 'business',
      openings: openings,
      asOf: v['asof']?.isNotEmpty == true ? v['asof']! : today,
      id: a != null && currencies.length == 1 ? a.id : '',
      linked: _linkedId(v['linked'] ?? '-'),
    );
    await run(() async {
      for (final e in entries) {
        final withSim = (v['sim'] ?? '').trim().isEmpty ? e : e.copyWith(sim: v['sim']!.replaceAll(RegExp(r'\D'), ''));
        await _api.upsertAccount(withSim.body());
      }
      await _load();
      return a == null ? (entries.length > 1 ? '${entries.length} accounts added, one per currency.' : 'Account added.') : 'Account updated.';
    });
  }

  String _linkedName(String id) {
    for (final x in _s?.accounts ?? const <LedgerAccount>[]) {
      if (x.id == id) return x.name;
    }
    return '-';
  }

  String _linkedId(String name) {
    if (name == '-') return '';
    for (final x in _s?.accounts ?? const <LedgerAccount>[]) {
      if (x.name == name) return x.id;
    }
    return '';
  }

  Future<void> _balance(LedgerAccount a) async {
    final v = await showFieldsDialog(context, a.name, [FieldSpec('balance', 'New balance', type: 'number', value: a.balance)], confirm: 'Update');
    if (v == null || v['balance']!.isEmpty) return;
    await run(() async {
      await _api.setBalance(a.id, v['balance']!);
      await _load();
      return 'Balance noted. Net worth recalculated.';
    });
  }

  Future<void> _rename(LedgerAccount a) async {
    final v = await showFieldsDialog(context, 'Rename', [FieldSpec('name', 'Name', value: a.name)]);
    if (v == null || v['name']!.isEmpty || v['name'] == a.name) return;
    await run(() async {
      await _api.renameAccount(a.id, v['name']!);
      await _load();
      return 'Renamed.';
    });
  }

  Future<void> _goal() async {
    final v = await showFieldsDialog(context, 'Add goal', const [
      FieldSpec('title', 'Goal'),
      FieldSpec('target', 'Target amount', type: 'number', value: '0'),
      FieldSpec('due', 'Target date (optional)', type: 'date'),
    ]);
    if (v == null) return;
    if (v['title']!.isEmpty) {
      setState(() => message = 'Name the goal first.');
      return;
    }
    await run(() async {
      await _api.addGoal(title: v['title']!, target: v['target']!, due: v['due']!);
      await _load();
      return 'Goal added.';
    });
  }

  Future<void> _snapshot() => run(() async {
        final net = await _api.snapshot();
        return 'Position frozen${net.isEmpty ? '' : ': $net'}.';
      });

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return message == null ? const Center(child: CircularProgressIndicator()) : ErrorRetry(message!, onRetry: _load);
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 96), children: [
      Wrap(spacing: 8, children: [
        OutlinedButton(key: const Key('add-account'), onPressed: busy ? null : _add, child: const Text('Add account')),
        OutlinedButton(key: const Key('add-goal'), onPressed: busy ? null : _goal, child: const Text('Add goal')),
        OutlinedButton(key: const Key('snapshot'), onPressed: busy ? null : _snapshot, child: const Text('Snapshot')),
      ]),
      msg(),
      const SectionLabel('Accounts'),
      if (s.accounts.isEmpty) Text('No accounts yet. Add cash, M-Pesa, bank, sacco, investments, and the debts too.', style: T.small),
      for (final a in s.accounts)
        Panel(
          key: Key('acct-${a.id}'),
          child: Row(children: [
            // Sconl, 12 Dec 2026: the entity's logo wherever accounts show.
            EntityLogo(text: '${a.institution} ${a.name}', size: 28, fallback: Icon(_accountIcon(a.type), size: 20, color: C.text2)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.name, style: T.body2),
                Text(accountLine(a), style: T.tiny),
              ]),
            ),
            VeilText('${a.isDebt ? '-' : ''}${money(a.amount.abs(), s.currency)}', style: T.body2.copyWith(color: a.isDebt ? C.red : C.text)),
            IconButton(key: Key('bal-${a.id}'), tooltip: 'Update the balance', icon: const Icon(Icons.edit_outlined, size: 18), onPressed: busy ? null : () => _balance(a)),
            IconButton(key: Key('ren-${a.id}'), tooltip: 'Rename', icon: const Icon(Icons.drive_file_rename_outline, size: 18), onPressed: busy ? null : () => _rename(a)),
            IconButton(key: Key('reg-${a.id}'), tooltip: 'Edit the account', icon: const Icon(Icons.tune_rounded, size: 18), onPressed: busy ? null : () => _edit(a)),
          ]),
        ),
      const SectionLabel('Goals'),
      if (s.goals.isEmpty) Text('No goals yet.', style: T.small),
      for (final g in s.goals)
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(g.title, style: T.body2),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: g.share),
            VeilText('${money(g.current, s.currency)} of ${money(g.target, s.currency)}${g.due.isEmpty ? '' : ', by ${g.due}'}', style: T.tiny),
          ]),
        ),
    ]);
  }
}

// ----------------------------------------------------------- income

class IncomeTab extends StatefulWidget {
  const IncomeTab({super.key, this.api});
  final LedgerApi? api;

  @override
  State<IncomeTab> createState() => _IncomeTabState();
}

class _IncomeTabState extends State<IncomeTab> with _Loads<IncomeTab> {
  LedgerApi get _api => widget.api ?? _defaultApi(context);
  LedgerSummary? _s;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final s = await _api.summary();
      if (mounted) setState(() => _s = s);
    } catch (e) {
      if (mounted) setState(() => message = _err(e));
    }
  }

  Future<void> _add() async {
    final v = await showFieldsDialog(context, 'Add income stream', const [
      FieldSpec('name', 'Stream name'),
      FieldSpec('amount', 'Expected amount per cycle', type: 'number', value: '0'),
      FieldSpec('recurs', 'Recurs', type: 'select', value: 'monthly', options: ['monthly', 'weekly', 'once']),
      FieldSpec('day', 'Day it usually lands', type: 'number', hint: 'Monthly streams only. Late streams get flagged.'),
      FieldSpec('source', 'Source'),
      FieldSpec('match', 'Match word', hint: 'How QMint entries are recognised as this stream.'),
    ]);
    if (v == null) return;
    if (v['name']!.isEmpty) {
      setState(() => message = 'Name the stream first.');
      return;
    }
    await run(() async {
      await _api.addIncome(name: v['name']!, amount: v['amount']!, recurs: v['recurs']!, day: v['day']!, source: v['source']!, match: v['match']!);
      await _load();
      return 'Stream configured.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return message == null ? const Center(child: CircularProgressIndicator()) : ErrorRetry(message!, onRetry: _load);
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 96), children: [
      Row(children: [
        OutlinedButton(key: const Key('add-income'), onPressed: busy ? null : _add, child: const Text('Add stream')),
        const SizedBox(width: 10),
        if (s.expectedMonthly > 0) VeilText('${money(s.expectedMonthly, s.currency)} expected monthly', style: T.tiny),
      ]),
      msg(),
      if (s.streams.isEmpty) Text('No streams configured. Start with the salary: the amount, the day it lands, and a match word.', style: T.small),
      for (final x in s.streams)
        Panel(
          key: Key('stream-${x.id}'),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.name, style: T.body2),
                Text('${x.source.isEmpty ? '' : '${x.source}, '}${x.dueDay > 0 ? 'by day ${x.dueDay}, ' : ''}${x.recurs}', style: T.tiny),
                Text(
                  x.paused
                      ? 'paused'
                      : x.overdue
                          ? 'not yet in: chase it'
                          : (x.received >= x.expected && x.expected > 0)
                              ? 'received'
                              : x.received > 0
                                  ? 'partial, ${money(x.received, s.currency)}'
                                  : 'expected',
                  style: T.tiny.copyWith(color: x.overdue ? C.red : C.text3),
                ),
              ]),
            ),
            VeilText(money(x.expected, s.currency), style: T.body2),
            TextButton(
              key: Key('toggle-${x.id}'),
              onPressed: busy
                  ? null
                  : () => run(() async {
                        await _api.setIncomeStatus(x.id, x.paused ? 'active' : 'paused');
                        await _load();
                        return null;
                      }),
              child: Text(x.paused ? 'Resume' : 'Pause'),
            ),
          ]),
        ),
    ]);
  }
}

// ----------------------------------------------------------- review

class ReviewTab extends StatefulWidget {
  const ReviewTab({super.key, this.api});
  final LedgerApi? api;

  @override
  State<ReviewTab> createState() => _ReviewTabState();
}

class _ReviewTabState extends State<ReviewTab> with _Loads<ReviewTab> {
  LedgerApi get _api => widget.api ?? _defaultApi(context);
  List<ReviewGroup>? _groups;
  final _picked = <String, String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final g = await _api.review();
      if (mounted) setState(() => _groups = g);
    } catch (e) {
      if (mounted) setState(() => message = _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    if (groups == null) return message == null ? const Center(child: CircularProgressIndicator()) : ErrorRetry(message!, onRetry: _load);
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 96), children: [
      Text('Grouped by counterparty, biggest first. Pick the right category and save.', style: T.tiny),
      msg(),
      if (groups.isEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Nothing to clarify.', key: const Key('review-empty'), style: T.small)),
      for (final g in groups)
        Panel(
          key: Key('review-${g.vendor}'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(g.vendor, style: T.body2)),
              Text('${g.count}x', style: T.tiny),
              const SizedBox(width: 8),
              VeilText(money(g.total, 'KES'), style: T.body2),
            ]),
            if (g.sample.isNotEmpty) Text(g.sample, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tiny),
            Row(children: [
              Expanded(
                child: DropdownButton<String>(
                  key: Key('review-cat-${g.vendor}'),
                  isExpanded: true,
                  value: _picked[g.vendor] ?? (reviewCategories.contains(g.category) ? g.category : reviewCategories.first),
                  items: [for (final c in reviewCategories) DropdownMenuItem(value: c, child: Text(c))],
                  onChanged: (v) => setState(() => _picked[g.vendor] = v ?? ''),
                ),
              ),
              FilledButton(
                key: Key('review-save-${g.vendor}'),
                onPressed: busy
                    ? null
                    : () => run(() async {
                          final to = _picked[g.vendor] ?? (reviewCategories.contains(g.category) ? g.category : reviewCategories.first);
                          final n = await _api.resolve(vendor: g.vendor, category: g.category, newCategory: to);
                          await _load();
                          return '$n transaction${n == 1 ? '' : 's'} moved to $to.';
                        }),
                child: const Text('Save'),
              ),
            ]),
          ]),
        ),
    ]);
  }
}

// ----------------------------------------------------------- report

/// The report on this device. Nothing here sends a figure to anyone.
class ReportTab extends StatefulWidget {
  const ReportTab({super.key, this.api, this.now});
  final LedgerApi? api;
  final DateTime Function()? now;

  @override
  State<ReportTab> createState() => _ReportTabState();
}

class _ReportTabState extends State<ReportTab> with _Loads<ReportTab> {
  LedgerApi get _api => widget.api ?? _defaultApi(context);
  late final Map<String, ReportPeriod> _presets = ReportPeriod.presets((widget.now ?? DateTime.now)());
  late String _period = _presets.keys.first;

  Future<void> _open(String format) => run(() async {
        final f = await _api.report(_presets[_period]!, format: format);
        final name = f.filename.isEmpty ? 'report.$format' : f.filename;
        final ok = await export_impl.saveAndOpenExport(name, f.bytes, mime: format == 'csv' ? 'text/csv' : 'text/html');
        return ok ? null : 'Saved, but nothing on this device opens that file.';
      });

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 96), children: [
        Text('Period', style: T.small),
        DropdownButton<String>(
          key: const Key('report-period'),
          isExpanded: true,
          value: _period,
          items: [for (final k in _presets.keys) DropdownMenuItem(value: k, child: Text(k))],
          onChanged: (v) => setState(() => _period = v ?? _period),
        ),
        Wrap(spacing: 8, children: [
          OutlinedButton(key: const Key('report-html'), onPressed: busy ? null : () => _open('html'), child: const Text('Open report')),
          OutlinedButton(key: const Key('report-csv'), onPressed: busy ? null : () => _open('csv'), child: const Text('Open CSV')),
        ]),
        const SizedBox(height: 8),
        Text('To get a PDF, open the report and print it to PDF. OneDrive is a read-only archive now, so reports stay on this device.', key: const Key('report-note'), style: T.small),
        msg(),
      ]);
}

// ----------------------------------------------------------- possessions and ventures

class AssetsTab extends StatefulWidget {
  const AssetsTab({super.key, this.api});
  final LedgerApi? api;

  @override
  State<AssetsTab> createState() => _AssetsTabState();
}

class _AssetsTabState extends State<AssetsTab> with _Loads<AssetsTab> {
  LedgerApi get _api => widget.api ?? _defaultApi(context);
  List<Possession>? _p;
  List<Venture>? _v;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool refresh = false}) async {
    try {
      final p = await _api.possessions();
      final v = await _api.ventures(refresh: refresh);
      if (mounted) {
        setState(() {
          _p = p;
          _v = v;
        });
      }
    } catch (e) {
      if (mounted) setState(() => message = _err(e));
    }
  }

  List<FieldSpec> _pFields(Possession? p) => [
        FieldSpec('item', 'Item', value: p?.item ?? ''),
        FieldSpec('category', 'Category', value: p?.category ?? ''),
        FieldSpec('value', 'Value', type: 'number', value: p?.value ?? ''),
        FieldSpec('acquiredDate', 'Acquired', type: 'date', value: p?.acquired ?? ''),
        FieldSpec('location', 'Location', value: p?.location ?? ''),
        FieldSpec('condition', 'Condition', value: p?.condition ?? ''),
        FieldSpec('notes', 'Notes', value: p?.notes ?? ''),
      ];

  Future<void> _editPossession(Possession? p) async {
    final v = await showFieldsDialog(context, p == null ? 'Add possession' : 'Edit ${p.item}', _pFields(p));
    if (v == null) return;
    if (v['item']!.isEmpty) {
      setState(() => message = 'Name the item first.');
      return;
    }
    await run(() async {
      await _api.upsertPossession(v, id: p?.id ?? '');
      await _load();
      return p == null ? 'Possession registered.' : 'Possession updated.';
    });
  }

  Future<void> _deletePossession(Possession p) async {
    if (!await _confirm(context, 'Discard "${p.item}"?', 'This removes the possession row entirely.', 'Discard')) return;
    await run(() async {
      await _api.deletePossession(p.id);
      await _load();
      return 'Possession discarded.';
    });
  }

  List<FieldSpec> _vFields(Venture? v) => [
        FieldSpec('name', 'Venture name', value: v?.name ?? ''),
        FieldSpec('kind', 'Kind', type: 'select', value: v?.kind ?? 'saas', options: ventureKinds),
        FieldSpec('category', 'Category', type: 'select', value: v?.category.isEmpty ?? true ? '-' : v!.category, options: ventureCategories, hint: 'Leave as "-" if unsure. It is never guessed for you.'),
        FieldSpec('url', 'Metrics endpoint URL', value: v?.url ?? ''),
        FieldSpec('authSecret', 'Name of the secret for its auth token', value: v?.authSecret ?? '', hint: 'The name only, never the token itself.'),
        FieldSpec('renderUrl', 'Deployed URL', value: v?.renderUrl ?? ''),
        FieldSpec('github', 'GitHub repo', value: v?.github ?? ''),
        FieldSpec('folder', 'OneDrive folder', value: v?.folder ?? ''),
        FieldSpec('note', 'Note', value: v?.note ?? ''),
      ];

  Future<void> _editVenture(Venture? v) async {
    final f = await showFieldsDialog(context, v == null ? 'Register venture' : 'Edit ${v.name}', _vFields(v));
    if (f == null) return;
    if (f['name']!.isEmpty) {
      setState(() => message = 'Name the venture first.');
      return;
    }
    await run(() async {
      await _api.upsertVenture(f, id: v?.id ?? '');
      await _load(refresh: true);
      return v == null ? 'Venture registered.' : 'Venture updated.';
    });
  }

  Future<void> _deleteVenture(Venture v) async {
    if (!await _confirm(context, 'Discard "${v.name}"?', 'This removes the venture row entirely, not just a status flip.', 'Discard')) return;
    await run(() async {
      await _api.deleteVenture(v.id);
      await _load(refresh: true);
      return 'Venture discarded.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ps = _p, vs = _v;
    if (ps == null || vs == null) return message == null ? const Center(child: CircularProgressIndicator()) : ErrorRetry(message!, onRetry: _load);
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 96), children: [
      msg(),
      Row(children: [
        const Expanded(child: SectionLabel('Possessions')),
        TextButton(key: const Key('add-possession'), onPressed: busy ? null : () => _editPossession(null), child: const Text('Add')),
      ]),
      if (ps.isEmpty) Text('Nothing registered yet. Track anything of value here: a laptop, a vehicle, equipment.', style: T.small),
      for (final p in ps)
        Panel(
          key: Key('poss-${p.id}'),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p.item}${p.category.isEmpty ? '' : ', ${p.category}'}', style: T.body2),
                Text([p.value.isEmpty ? '' : 'KES ${p.value}', p.location, p.condition, p.acquired].where((x) => x.isNotEmpty).join(' Â· '), style: T.tiny),
              ]),
            ),
            TextButton(onPressed: busy ? null : () => _editPossession(p), child: const Text('Edit')),
            TextButton(key: Key('poss-del-${p.id}'), onPressed: busy ? null : () => _deletePossession(p), child: Text('Discard', style: TextStyle(color: C.red))),
          ]),
        ),
      Row(children: [
        const Expanded(child: SectionLabel('Ventures')),
        TextButton(
          key: const Key('discover'),
          onPressed: busy
              ? null
              : () => run(() async {
                    final n = await _api.discoverVentures();
                    await _load(refresh: true);
                    return n > 0 ? '$n new venture candidate${n == 1 ? '' : 's'} added. Assign categories.' : 'No new venture folders found.';
                  }),
          child: const Text('Sync from OneDrive'),
        ),
        TextButton(key: const Key('add-venture'), onPressed: busy ? null : () => _editVenture(null), child: const Text('Add')),
      ]),
      if (vs.isEmpty) Text('Nothing plugged in yet. Give a product a metrics endpoint returning flat JSON and add it here.', style: T.small),
      for (final v in vs)
        Panel(
          key: Key('vent-${v.id}'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${v.name}, ${v.kind}${v.category.isEmpty ? ', category unset' : ', ${v.category}'}', style: T.body2)),
              TextButton(onPressed: busy ? null : () => _editVenture(v), child: const Text('Edit')),
              TextButton(key: Key('vent-del-${v.id}'), onPressed: busy ? null : () => _deleteVenture(v), child: Text('Discard', style: TextStyle(color: C.red))),
            ]),
            if (v.metrics.isNotEmpty) Wrap(spacing: 12, children: [for (final e in v.metrics.entries.take(8)) Text('${e.key}: ${e.value}', style: T.tiny)])
            else if (v.error.isNotEmpty) Text('unreachable: ${v.error}', style: T.tiny.copyWith(color: C.amber))
            else Text(v.url.isEmpty ? 'no endpoint configured yet' : 'no data yet', style: T.tiny),
          ]),
        ),
    ]);
  }
}

/// BI26121238: "USD 10.00, KES 50.00" (or a bare number for one currency) as an opening balance per currency.
Map<String, double> parseOpenings(String text, List<String> currencies) {
  final out = <String, double>{};
  for (final m in RegExp(r'([A-Za-z]{3})\s*([\d,]*\.?\d+)').allMatches(text)) {
    out[m.group(1)!.toUpperCase()] = double.tryParse(m.group(2)!.replaceAll(',', '')) ?? 0;
  }
  if (out.isEmpty) {
    final n = double.tryParse(text.replaceAll(RegExp(r'[^\d.\-]'), '')) ?? 0;
    for (final c in currencies) {
      out[c.toUpperCase()] = n;
    }
  }
  return out;
}

/// One account's line under its name: kind, bank, last four, owner, currency and as-of.
String accountLine(LedgerAccount a) {
  final r = registerEntryOf(a);
  return [
    r?.kind ?? a.type,
    r?.institution ?? a.institution,
    if (r != null && r.last4.isNotEmpty) '···${r.last4}',
    if (r != null && r.business) 'business',
    if (r != null) r.currency,
    if (a.asOf.isNotEmpty) 'as of ${a.asOf}',
  ].where((x) => x.isNotEmpty).join(', ');
}

IconData _accountIcon(String type) => switch (type) {
      'card' => Icons.credit_card_rounded,
      'mobile-money' => Icons.phone_android_rounded,
      'debt' => Icons.request_quote_rounded,
      'cash' => Icons.payments_rounded,
      _ => Icons.account_balance_rounded,
    };
