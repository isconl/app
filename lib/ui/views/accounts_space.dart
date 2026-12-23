import 'dart:async';

import '../widgets/dashboard/space_dashboard.dart';
import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../data/accounts_data.dart';
import '../../theme.dart';
import '../widgets/common.dart';
import '../widgets/space_header.dart';

/// BI26102401: the Accounts space in Systems. The shared search entry above exactly three tabs: Addresses (every email
/// address ever used, old and throwaway included), Sign-ups (what each address is signed up to) and AI seats (Claude and
/// agy accounts with live usage from slate, ranked by when each can work again, BI26110301). Passwords, codes and keys are never stored; only the Bitwarden item name is.
class AccountsSpace extends StatefulWidget {
  const AccountsSpace({super.key, this.api, this.clock, this.initialTab = 0});

  /// 0 Addresses, 1 Sign-ups, 2 AI seats. The home card opens Sign-ups.
  final int initialTab;

  /// Overrides for tests; the app passes none and gets the live client.
  final AccountsApi? api;
  final DateTime Function()? clock;

  @override
  State<AccountsSpace> createState() => _AccountsSpaceState();
}

class _AccountsSpaceState extends State<AccountsSpace> {
  AccountsApi? _api;
  int _refresh = 0;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _api ??= widget.api ?? HttpAccountsApi(AppScope.of(context).api);
  }

  void _reload() => setState(() => _refresh++);

  @override
  Widget build(BuildContext context) {
    final api = _api!;
    return SpaceView(
      space: 'accounts',
      // A caller that names a tab (revenue actions opens Sign-ups) opens it once; otherwise Overview (BI26112930).
      openTab: widget.initialTab == 0 ? null : widget.initialTab + 1,
      searchHint: 'Search addresses and sign-ups',
      onSearch: (ctx) => ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Use the filters on each tab.'))),
      tabs: [
        // BI26112930: Accounts' dashboard.
        SpaceTab('Overview', AccountsDashboard(key: ValueKey('o$_refresh'), api: api, now: _now)),
        SpaceTab('Addresses', _AddressesTab(key: ValueKey('a$_refresh'), api: api, now: _now, onChanged: _reload)),
        SpaceTab('Sign-ups', _SignUpsTab(key: ValueKey('s$_refresh'), api: api, now: _now, onChanged: _reload)),
        SpaceTab('AI seats', _SeatsTab(key: ValueKey('t$_refresh'), api: api, now: _now)),
      ],
    );
  }
}

class _Loader<T> extends StatefulWidget {
  const _Loader({required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext, T) builder;
  @override
  State<_Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<_Loader<T>> {
  late final Future<T> _f = widget.load();
  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _f,
        builder: (ctx, snap) {
          if (snap.hasError) return EmptyState('Could not load', '${snap.error}', icon: Icons.cloud_off_rounded);
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return widget.builder(ctx, snap.data as T);
        },
      );
}

Widget _card(List<Widget> children, {Key? key, bool dim = false}) => Opacity(
      opacity: dim ? 0.55 : 1,
      child: Container(
        key: key,
        margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.surface, border: Border.all(color: C.border), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      ),
    );

// ── Addresses ───────────────────────────────────────────────────────────────

class _AddressesTab extends StatelessWidget {
  const _AddressesTab({super.key, required this.api, required this.now, required this.onChanged});
  final AccountsApi api;
  final DateTime Function() now;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => _Loader<(List<AccountAddress>, BreachStatus)>(
        load: () async {
          final addrs = await api.addresses();
          BreachStatus b;
          try {
            b = await api.breaches();
          } on AccountsException {
            b = const BreachStatus();
          }
          return (addrs, b);
        },
        builder: (ctx, data) {
          final all = data.$1, breach = data.$2;
          final single = recoverySinglePoints(all);
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(breach.line, key: const Key('breach-line'), style: T.small.copyWith(color: breach.enabled ? C.text2 : C.text3)),
              ),
              if (breach.fresh.isNotEmpty)
                _card(key: const Key('breach-notice'), [
                  for (final b in breach.fresh)
                    Text('New breach: ${b.breach} (${b.date == null ? 'date unknown' : b.date!.toIso8601String().substring(0, 10)}) exposed ${b.address}.', style: T.body2.copyWith(color: C.red)),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      key: const Key('breach-dismiss'),
                      onPressed: () async {
                        await api.markBreachesNotified();
                        onChanged();
                      },
                      child: const Text('Got it'),
                    ),
                  ),
                ]),
              for (final a in single)
                _card(key: Key('recovery-warning-$a'), [
                  Text('$a is the only recovery route for ${recoveryChain(all)[a]!.length} addresses.', style: T.body2.copyWith(color: C.amber)),
                ]),
              for (final a in all) _addressCard(a, breach.forAddress(a.address)),
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton.icon(
                  key: const Key('add-address'),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add an address'),
                  onPressed: () => _addDialog(ctx),
                ),
              ),
            ],
          );
        },
      );

  Widget _addressCard(AccountAddress a, List<Breach> breaches) => _card(key: Key('address-${a.address}'), dim: a.closedOut, [
        Text(a.address, style: T.body.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text([a.provider, a.purpose, a.status].where((s) => s.isNotEmpty).join(' · '), style: T.small.copyWith(color: C.text3)),
        if (!a.mine)
          Container(
            key: Key('not-mine-${a.address}'),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: C.redBg, borderRadius: BorderRadius.circular(8)),
            child: Text('Not mine. Never write through this address.', style: T.small.copyWith(color: C.red, fontWeight: FontWeight.w700)),
          ),
        if (a.recoveryAddress.isNotEmpty || a.recoveryPhoneLast2.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Recovery: ${a.recoveryAddress}${a.recoveryPhoneLast2.isEmpty ? '' : ' · phone …${a.recoveryPhoneLast2}'}', style: T.small),
          ),
        if (a.twoFa.isNotEmpty) Text('2FA: ${a.twoFa}', style: T.small),
        if (breaches.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Breaches: ${breaches.map((b) => '${b.breach}${b.date == null ? '' : ' ${b.date!.toIso8601String().substring(0, 4)}'}').join(', ')}', key: Key('breaches-${a.address}'), style: T.small.copyWith(color: C.red)),
          ),
        if (a.bitwardenItem.isNotEmpty) Text('Bitwarden item: ${a.bitwardenItem}', style: T.small),
        if (a.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(a.note, style: T.small.copyWith(color: C.text2))),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(lastSeenLabel(a.lastSeen, a.lastSeenSource, now()), style: T.tiny.copyWith(color: C.text3)),
        ),
        if (staleForReview(a.lastSeen, now())) Text('Unseen for a year. Close or keep?', style: T.small.copyWith(color: C.amber)),
      ]);

  Future<void> _addDialog(BuildContext context) async {
    final addr = TextEditingController(), note = TextEditingController(), bw = TextEditingController();
    String purpose = 'personal';
    bool mine = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Add an address'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(key: const Key('field-address'), controller: addr, decoration: const InputDecoration(labelText: 'Address')),
              DropdownButton<String>(
                value: purpose,
                items: [for (final p in const ['work', 'personal', 'business', 'throwaway', 'legacy']) DropdownMenuItem(value: p, child: Text(p))],
                onChanged: (v) => set(() => purpose = v ?? purpose),
              ),
              SwitchListTile(title: const Text('Mine'), value: mine, onChanged: (v) => set(() => mine = v)),
              TextField(key: const Key('field-bitwarden'), controller: bw, decoration: const InputDecoration(labelText: 'Bitwarden item name (never the password)')),
              TextField(key: const Key('field-note'), controller: note, decoration: const InputDecoration(labelText: 'Note')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(key: const Key('save-address'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || addr.text.trim().isEmpty || !context.mounted) return;
    try {
      await api.addAddress(AccountAddress(address: addr.text.trim(), purpose: purpose, mine: mine, bitwardenItem: bw.text.trim(), note: note.text.trim()));
      onChanged();
    } on AccountsException catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

// ── Sign-ups ────────────────────────────────────────────────────────────────

class _SignUpsTab extends StatefulWidget {
  const _SignUpsTab({super.key, required this.api, required this.now, required this.onChanged});
  final AccountsApi api;
  final DateTime Function() now;
  final VoidCallback onChanged;
  @override
  State<_SignUpsTab> createState() => _SignUpsTabState();
}

class _SignUpsTabState extends State<_SignUpsTab> {
  bool _paid = false, _soon = false;
  String _status = '';

  @override
  Widget build(BuildContext context) => _Loader<(List<SignUp>, List<SignUpSuggestion>)>(
        load: () async {
          final ups = await widget.api.signUps();
          List<SignUpSuggestion> sug;
          try {
            sug = await widget.api.suggestions();
          } on AccountsException {
            sug = const [];
          }
          return (ups, sug);
        },
        builder: (ctx, data) {
          final all = data.$1, suggestions = data.$2;
          final now = widget.now();
          final shown = [
            for (final s in all)
              if ((!_paid || s.costsMoney) && (!_soon || s.renewsWithin(30, now)) && (_status.isEmpty || s.status == _status)) s,
          ];
          final totals = monthlyTotals(all);
          final dueSoon = [for (final s in all) if (s.renewsWithin(14, now)) s];
          return ListView(
            children: [
              _suggestionCard(ctx, suggestions),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  totals.isEmpty ? 'No paid sign-ups' : 'Monthly: ${totals.entries.map((e) => '${e.key} ${e.value.toStringAsFixed(2)}').join(' · ')}',
                  key: const Key('monthly-total'),
                  style: T.body.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (dueSoon.isNotEmpty)
                _card(key: const Key('renewal-notice'), [
                  Text('Renews in the next 14 days: ${dueSoon.map((s) => s.service).join(', ')}', style: T.body2.copyWith(color: C.amber)),
                ]),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Wrap(spacing: 8, children: [
                  Pill('Costs money', key: const Key('filter-paid'), selected: _paid, onTap: () => setState(() => _paid = !_paid)),
                  Pill('Renews in 30 days', key: const Key('filter-soon'), selected: _soon, onTap: () => setState(() => _soon = !_soon)),
                  for (final st in const ['active', 'trial', 'retiring', 'retired', 'cancelled', 'unknown'])
                    Pill(st, key: Key('filter-$st'), selected: _status == st, onTap: () => setState(() => _status = _status == st ? '' : st)),
                ]),
              ),
              if (shown.isEmpty)
                EmptyState(all.isEmpty ? 'No sign-ups yet' : 'None match', all.isEmpty
                    ? 'Add one, or import a list. An account being retired (an old Google Photos, say) is tracked here as retiring, with its checklist: export, in hold, count verified, deleted.'
                    : 'Clear a filter to see the rest.', icon: Icons.mark_email_unread_rounded),
              for (final s in shown)
                _card(key: Key('signup-${s.service}-${s.address}'), [
                  Row(children: [
                    Expanded(child: Text(s.service, style: T.body.copyWith(fontWeight: FontWeight.w700))),
                    _statusChip(s.status),
                  ]),
                  Text('${s.address}${s.plan.isEmpty ? '' : ' · ${s.plan}'}', style: T.small.copyWith(color: C.text3)),
                  if (s.retiring)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(spacing: 10, runSpacing: 2, children: [
                        for (final (k, label) in retireSteps)
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(s.retire.containsKey(k) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                size: 14, color: s.retire.containsKey(k) ? C.green : C.text3),
                            const SizedBox(width: 4),
                            Text(s.retire.containsKey(k) ? '$label: ${s.retire[k]}' : label, style: T.tiny),
                          ]),
                      ]),
                    ),
                  if (s.costsMoney) Text('${s.currency} ${s.monthlyCost.toStringAsFixed(2)} a month${s.renewal == null ? '' : ' · renews ${s.renewal!.toIso8601String().substring(0, 10)}'}', style: T.small),
                  Text('2FA ${s.twoFaOn ? 'on' : 'off'}${s.bitwardenItem.isEmpty ? '' : ' · Bitwarden: ${s.bitwardenItem}'}', style: T.small),
                  Text(lastSeenLabel(s.lastSeen, s.lastSeenSource, now), style: T.tiny.copyWith(color: C.text3)),
                  if (staleForReview(s.lastSeen, now)) Text('Unseen for a year. Close or keep?', style: T.small.copyWith(color: C.amber)),
                ]),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(key: const Key('add-signup'), icon: const Icon(Icons.add_rounded), label: const Text('Add'), onPressed: () => _addDialog(ctx)),
                  OutlinedButton.icon(key: const Key('scan-mail'), icon: const Icon(Icons.mark_email_read_rounded), label: const Text('Scan mail'), onPressed: () => _scan(ctx)),
                  OutlinedButton.icon(key: const Key('import-signups'), icon: const Icon(Icons.upload_file_rounded), label: const Text('Import a list'), onPressed: () => _importDialog(ctx)),
                ]),
              ),
            ],
          );
        },
      );

  /// One suggestion at a time: Accept adds the sign-up (last seen = the last mail date, source mail), Not a sign-up
  /// never suggests it again, Later keeps it queued. Only the sender, subject and date were read; no mail text is shown.
  Widget _suggestionCard(BuildContext context, List<SignUpSuggestion> list) {
    if (list.isEmpty) return const SizedBox.shrink();
    final x = list.first;
    String day(DateTime? d) => d == null ? 'unknown' : d.toIso8601String().substring(0, 10);
    Future<void> act(String decision) async {
      try {
        await widget.api.decide(x.id, decision);
        widget.onChanged();
      } on AccountsException catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }

    return _card(key: Key('suggestion-${x.id}'), [
      Text('Found in your mail (${list.length} to look at)', style: T.small.copyWith(color: C.text3)),
      const SizedBox(height: 4),
      Text('${x.service} (${x.domain})', style: T.body.copyWith(fontWeight: FontWeight.w700)),
      Text('${x.address} · first mail ${day(x.firstMail)} · last mail ${day(x.lastMail)} · ${x.count} mails${x.paid ? ' · looks paid' : ''}', style: T.small),
      Wrap(children: [
        TextButton(key: const Key('suggestion-accept'), onPressed: () => act('accept'), child: const Text('Accept')),
        TextButton(key: const Key('suggestion-never'), onPressed: () => act('never'), child: const Text('Not a sign-up')),
        TextButton(key: const Key('suggestion-later'), onPressed: () => act('later'), child: const Text('Later')),
      ]),
    ]);
  }

  Future<void> _scan(BuildContext context) async {
    try {
      final r = await widget.api.scanMail();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(r.mailboxes == 0 ? 'No mailbox is connected.' : 'Scanned ${r.mailboxes} mailbox(es): ${r.added} new.${r.failed > 0 ? ' ${r.failed} failed.' : ''}'),
      ));
      widget.onChanged();
    } on AccountsException catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _addDialog(BuildContext context) async {
    final service = TextEditingController(), addr = TextEditingController(), cost = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add a sign-up'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(key: const Key('field-service'), controller: service, decoration: const InputDecoration(labelText: 'Service')),
          TextField(key: const Key('field-signup-address'), controller: addr, decoration: const InputDecoration(labelText: 'Address used')),
          TextField(key: const Key('field-cost'), controller: cost, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Monthly cost (USD)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(key: const Key('save-signup'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || service.text.trim().isEmpty || !context.mounted) return;
    await widget.api.addSignUp(SignUp(service: service.text.trim(), address: addr.text.trim(), monthlyCost: double.tryParse(cost.text) ?? 0));
    widget.onChanged();
  }

  Future<void> _importDialog(BuildContext context) async {
    final text = TextEditingController();
    ImportPreview? preview;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Import a list'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Columns: address, service, plan, cost, renewal, note. Password columns are refused.'),
              TextField(key: const Key('import-text'), controller: text, maxLines: 6),
              if (preview != null)
                Text(preview!.ok ? '${preview!.rows.length} rows ready to add.' : preview!.refusal!, key: const Key('import-result'), style: TextStyle(color: preview!.ok ? C.text2 : C.red)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(key: const Key('import-preview'), onPressed: () => set(() => preview = AccountsImport.parse(text.text)), child: const Text('Preview')),
            TextButton(key: const Key('import-commit'), onPressed: preview?.ok == true ? () => Navigator.pop(ctx, true) : null, child: const Text('Add')),
          ],
        ),
      ),
    );
    if (go != true || preview == null || !preview!.ok) return;
    await widget.api.importSignUps(preview!.rows);
    widget.onChanged();
  }
}

// ── AI seats ────────────────────────────────────────────────────────────────

/// BI26110301: every seat, ranked by pulse: free now at the top, then no reading, then partly free, then waiting
/// (soonest reset first, so a seat climbs as its reset nears). The list re-ranks every minute. The reset button on the
/// right says "this seat is spent": its pools reset a full window (168 h) from now and it drops to the bottom; a long
/// press sets the hours exactly (for a reading like "Refreshes in 97h 43m").
/// BI26121009: a sign-up's lifecycle as a coloured chip.
Widget _statusChip(String status) {
  final c = switch (status) {
    'active' => C.green,
    'trial' => C.cyan,
    'retiring' => C.amber,
    'retired' || 'cancelled' => C.text3,
    _ => C.text2,
  };
  return Container(
    key: Key('signup-status-$status'),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withValues(alpha: 0.5))),
    child: Text(status, style: T.tiny.copyWith(color: c, fontWeight: FontWeight.w600)),
  );
}

class _SeatsTab extends StatefulWidget {
  const _SeatsTab({super.key, required this.api, required this.now});
  final AccountsApi api;
  final DateTime Function() now;
  @override
  State<_SeatsTab> createState() => _SeatsTabState();
}

class _SeatsTabState extends State<_SeatsTab> {
  List<AiSeat>? _seats;
  Object? _error;
  Timer? _tick;
  String? _busy;

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => _load());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await widget.api.seats();
      if (mounted) {
        setState(() {
          _seats = s;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _seats == null ? e : null);
    }
  }

  String _pct(double? v) => v == null ? 'no reading' : '${v.round()}%';

  Future<void> _reset(BuildContext context, AiSeat s, {double? hours}) async {
    setState(() => _busy = s.account);
    try {
      final list = await widget.api.resetSeat(s.account, hours: hours);
      if (!mounted || !context.mounted) return;
      setState(() => _seats = list);
      final h = hours ?? s.windowH;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${s.account} resets in ${h == h.roundToDouble() ? h.round() : h} h. Moved down.'),
        action: SnackBarAction(label: 'Undo', onPressed: () async {
          await widget.api.restoreSeat(s);
          await _load();
        }),
      ));
    } on AccountsException catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// "97h 43m", "97.5", "97" -> hours.
  static double? parseHours(String t) {
    final s = t.trim().toLowerCase();
    final hm = RegExp(r'^(\d+)\s*h(?:\s*(\d+)\s*m)?$').firstMatch(s);
    if (hm != null) return int.parse(hm.group(1)!) + (hm.group(2) == null ? 0 : int.parse(hm.group(2)!) / 60);
    final n = double.tryParse(s);
    return n == null || n < 0 || n > 744 ? null : n;
  }

  Future<void> _resetHours(BuildContext context, AiSeat s) async {
    final ctl = TextEditingController(text: s.windowH.round().toString());
    final h = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reset ${s.account} in'),
        content: TextField(
          key: const Key('seat-hours'),
          controller: ctl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Hours, or "97h 43m"'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(key: const Key('seat-hours-save'), onPressed: () => Navigator.pop(ctx, parseHours(ctl.text)), child: const Text('Set')),
        ],
      ),
    );
    if (h != null && context.mounted) await _reset(context, s, hours: h);
  }

  Color _dot(String status) => switch (status) { 'available' => C.green, 'partial' => C.amber, 'waiting' => C.red, _ => C.text3 };

  @override
  Widget build(BuildContext context) {
    final seats = _seats;
    if (seats == null) {
      return _error == null ? const Center(child: CircularProgressIndicator()) : EmptyState('Could not load', '$_error', icon: Icons.cloud_off_rounded);
    }
    if (seats.isEmpty) return const EmptyState('No AI seats', 'Seats appear when slate reports an account.', icon: Icons.smart_toy_rounded);
    final now = widget.now();
    final read = seats.where((s) => s.hasReading).length;
    final free = seats.where((s) => s.shownStatus == 'available').length;
    return ListView(children: [
      if (read == 0)
        _card(key: const Key('seats-no-readings'), [
          Text('No machine reports agy usage', style: T.body.copyWith(fontWeight: FontWeight.w700, color: C.amber)),
          Text('These ${seats.length} seats are listed from slate, but no machine has sent a usage reading since the Windows '
              'machine went, so none can be called free or spent. Tap ↻ on a seat when it runs out to record its reset.',
              style: T.small.copyWith(color: C.text2)),
        ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(read == 0
            ? '${seats.length} seats, none read yet. Tap ↻ when a seat runs out; hold it to set the hours.'
            : '$free of ${seats.length} free now ($read read). Tap ↻ when a seat runs out; hold it to set the hours.',
            key: const Key('seats-summary'), style: T.small.copyWith(color: C.text2)),
      ),
      for (final s in seats)
        _card(key: Key('seat-${s.account}'), [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 6, right: 8), child: StatusDot(_dot(s.shownStatus), glow: s.shownStatus == 'available')),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s.account} (${s.provider})', style: T.body.copyWith(fontWeight: FontWeight.w700)),
                Text(seatQuotaLine(s, now), key: Key('seat-quota-${s.account}'), style: T.body2),
                if (s.models.isNotEmpty) Text(s.models, key: Key('seat-models-${s.account}'), style: T.small.copyWith(color: C.text2)),
                if ([s.address, s.plan].any((x) => x.isNotEmpty))
                  Text([if (s.address != s.account) s.address, s.plan].where((x) => x.isNotEmpty).join(' · '), style: T.small.copyWith(color: C.text3)),
                if (s.paidBy.isNotEmpty) Text('Paid by ${s.paidBy}', style: T.small),
                if (s.fiveHourPct != null || s.sevenDayPct != null) Text('5-hour ${_pct(s.fiveHourPct)} · 7-day ${_pct(s.sevenDayPct)}', style: T.small),
                if (s.machine.isNotEmpty || s.sessionsToday > 0) Text('${s.machine.isEmpty ? '' : '${s.machine} · '}${s.sessionsToday} sessions today', style: T.small),
              ]),
            ),
            GestureDetector(
              onLongPress: _busy == null ? () => _resetHours(context, s) : null,
              child: IconButton(
                key: Key('seat-reset-${s.account}'),
                tooltip: 'Spent: reset in ${s.windowH.round()} h (hold to set hours)',
                icon: _busy == s.account ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.restart_alt_rounded),
                onPressed: _busy == null ? () => _reset(context, s) : null,
              ),
            ),
          ]),
        ]),
    ]);
  }
}

/// BI26112930: the square is what the sign-ups cost a month, renewals due in 30 days beneath; beside it two-factor
/// coverage and the busiest AI seat; the strip counts addresses, sign-ups and seats; then cost by service.
class AccountsDashboard extends StatefulWidget {
  const AccountsDashboard({super.key, required this.api, required this.now});
  final AccountsApi api;
  final DateTime Function() now;

  @override
  State<AccountsDashboard> createState() => _AccountsDashboardState();
}

class _AccountsDashboardState extends State<AccountsDashboard> {
  late final Future<(List<AccountAddress>, List<SignUp>, List<AiSeat>)> _load = () async {
    final a = await widget.api.addresses().catchError((_) => <AccountAddress>[]);
    final s = await widget.api.signUps().catchError((_) => <SignUp>[]);
    final t = await widget.api.seats().catchError((_) => <AiSeat>[]);
    return (a, s, t);
  }();

  @override
  Widget build(BuildContext context) => FutureBuilder<(List<AccountAddress>, List<SignUp>, List<AiSeat>)>(
        future: _load,
        builder: (context, snap) {
          if (!snap.hasData) return const SizedBox(height: 240, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
          final (addresses, signUps, seats) = snap.data!;
          final now = widget.now();
          final live = signUps.where((x) => x.status != 'closed').toList();
          final monthly = live.fold<double>(0, (a, x) => a + x.monthlyCost);
          final currency = live.map((x) => x.currency).firstWhere((c) => c.isNotEmpty, orElse: () => '');
          final renewing = live.where((x) => x.renewal != null && x.renewal!.isAfter(now) && x.renewal!.isBefore(now.add(const Duration(days: 30)))).toList()
            ..sort((a, b) => a.renewal!.compareTo(b.renewal!));
          final twoFa = live.where((x) => x.twoFaOn).length;
          final busiest = [...seats]..sort((a, b) => (b.fiveHourPct ?? 0).compareTo(a.fiveHourPct ?? 0));
          final cost = {for (final x in live) if (x.costsMoney) x.service: x.monthlyCost};
          String money(double v) => '${currency.isEmpty ? '' : '$currency '}${v.toStringAsFixed(v >= 100 ? 0 : 2)}';
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
            child: SpaceDashboard(
              layout: DashLayout.mirror,
              key: const Key('accounts-dashboard'),
              hero: DashHero(
                main: DashStat(label: 'A month on sign-ups', value: monthly, format: money, icon: Icons.payments_rounded, color: C.amber,
                    sub: '${cost.length} paid of ${live.length}', detail: (_) => DashBreakdown(items: cost, format: money)),
                second: DashStat(label: 'renew in 30 days', value: renewing.length.toDouble(), icon: Icons.event_repeat_rounded,
                    color: renewing.isEmpty ? C.greenBright : C.red,
                    sub: renewing.isEmpty ? null : 'next: ${renewing.first.service}'),
              ),
              side: [
                DashStat(label: 'Two-factor on', value: live.isEmpty ? 0 : twoFa * 100 / live.length, format: (v) => '${v.round()}%',
                    icon: Icons.verified_user_rounded, color: twoFa == live.length ? C.greenBright : C.amber, sub: '${live.length - twoFa} without'),
                DashStat(label: 'Busiest AI seat', value: busiest.isEmpty ? 0 : (busiest.first.fiveHourPct ?? 0), format: (v) => busiest.isEmpty ? '-' : '${v.round()}%',
                    icon: Icons.smart_toy_rounded, color: const Color(0xFFBC8CFF), sub: busiest.isEmpty ? null : busiest.first.account),
              ],
              tri: [
                DashStat(label: 'addresses', value: addresses.where((a) => !a.closedOut).length.toDouble(), color: C.text),
                DashStat(label: 'sign-ups', value: live.length.toDouble(), color: C.greenBright),
                DashStat(label: 'seats in use', value: seats.length.toDouble(), color: const Color(0xFF58A6FF)),
              ],
              blocks: [
                DashBlock(title: 'Cost by service', caption: 'Each month.', accent: C.amber, child: DashBreakdown(items: cost, format: money, max: 8)),
              ],
            ),
          );
        },
      );
}
