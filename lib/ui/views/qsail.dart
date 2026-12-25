/// BI26112923: QSail, every site and portal in Sconl's sail tenant.
///
/// Sconl, 29 Nov 2026: "in the qsail, i need all my sites wired in, all sites in my tenant, their traffic, their state,
/// ability to do some editing of the content in the live sites", and "ensure my sail tenant houses all my sites and all
/// my portals".
///
/// The list comes from sail's tenant API (`GET /api/v1/sites`, the tenant taken from the token). Until sail verifies
/// guard tokens (BV26112901) that API refuses every caller, so the view falls back to the estate's live hosts (Slate
/// doc ESTATE.md, mirrored in [estateSites]) and says so in one line. Every site is checked from the phone, live:
/// the answer's status and how long it took, kept for the last twenty checks as a small trend, refreshed every minute
/// while the view is open. Traffic and page editing read and write sail's per-site routes and light up as those open.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../theme.dart';
import '../brand.dart';
import '../widgets/centered_card.dart';
import '../widgets/space_header.dart' show SpaceViewLabel;
import '../widgets/dashboard/space_dashboard.dart';
import '../widgets/common.dart' show MiniSpinner, toast;

/// The sail API base.
const sailBase = 'https://sail.qprow.com';

class SailSite {
  const SailSite({required this.host, required this.name, required this.kind, required this.engine, this.id});
  final String host, name, kind, engine;
  final String? id;
  bool get isPortal => kind == 'portal';
}

/// The estate's live hosts (Slate doc ESTATE.md, read again 24 Dec 2026): what sail's tenant must hold (BV26112902).
const estateSites = <SailSite>[
  SailSite(host: 'sconl.acexoft.com', name: 'iArc site', kind: 'site', engine: 'practice'),
  SailSite(host: 'sail.qprow.com', name: 'QSail', kind: 'portal', engine: 'sail'),
  SailSite(host: 'tide.qprow.com', name: 'QTide', kind: 'portal', engine: 'tide'),
  SailSite(host: 'deck.qprow.com', name: 'QDeck', kind: 'portal', engine: 'deck'),
  SailSite(host: 'aria.qprow.com', name: 'Aria', kind: 'portal', engine: 'aria'),
  SailSite(host: 'cove.qprow.com', name: 'Cove', kind: 'portal', engine: 'cove'),
  SailSite(host: 'beau.qprow.com', name: 'Beau', kind: 'site', engine: 'beau'),
  SailSite(host: 'isconl.acexoft.com', name: 'iSconl hub', kind: 'portal', engine: 'hub'),
  SailSite(host: 'slate.acexoft.com', name: 'xSlate', kind: 'portal', engine: 'slate'),
  SailSite(host: 'id.acexoft.com', name: 'QAce ID', kind: 'portal', engine: 'portus'),
  SailSite(host: 'bearing.acexoft.com', name: 'bearing', kind: 'portal', engine: 'bearing'),
  SailSite(host: 'ledger.acexoft.com', name: 'ledger', kind: 'portal', engine: 'ledger'),
  SailSite(host: 'abacus.acexoft.com', name: 'abacus', kind: 'portal', engine: 'abacus'),
  SailSite(host: 'aquifer.acexoft.com', name: 'aquifer', kind: 'site', engine: 'aquifer'),
  SailSite(host: 'empress.acexoft.com', name: 'empress', kind: 'site', engine: 'statics'),
  SailSite(host: 'fanfare.acexoft.com', name: 'fanfare', kind: 'site', engine: 'statics'),
  SailSite(host: 'wishbox.acexoft.com', name: 'wishbox', kind: 'site', engine: 'statics'),
  SailSite(host: 'stern.acexoft.com', name: 'stern', kind: 'site', engine: 'stern'),
];

class SiteCheck {
  const SiteCheck(this.status, this.ms, this.at);
  final int status; // 0: no answer
  final int ms;
  final DateTime at;
  bool get up => status >= 200 && status < 400;
}

/// Reads sail's tenant API and probes each site.
class SailClient {
  SailClient({http.Client? client, this.token}) : _http = client ?? http.Client();
  final http.Client _http;
  String? token;

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  /// The tenant's sites, or null when sail will not answer for this caller yet.
  Future<List<SailSite>?> sites() async {
    try {
      final r = await _http.get(Uri.parse('$sailBase/api/v1/sites'), headers: _headers).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body);
      final list = j is Map ? j['sites'] : j;
      if (list is! List) return null;
      return [
        for (final s in list)
          if (s is Map)
            SailSite(
              id: '${s['id'] ?? s['slug'] ?? ''}',
              host: '${s['host'] ?? s['domain'] ?? ''}',
              name: '${s['name'] ?? s['title'] ?? s['host'] ?? ''}',
              kind: '${s['kind'] ?? 'site'}',
              engine: '${s['engine'] ?? 'vela'}',
            ),
      ];
    } catch (_) {
      return null;
    }
  }

  Future<SiteCheck> probe(String host) async {
    final sw = Stopwatch()..start();
    try {
      final r = await _http.get(Uri.https(host, '/'), headers: const {'Accept': 'text/html'}).timeout(const Duration(seconds: 10));
      return SiteCheck(r.statusCode, sw.elapsedMilliseconds, DateTime.now());
    } catch (_) {
      return SiteCheck(0, sw.elapsedMilliseconds, DateTime.now());
    }
  }

  /// Visits per day for a site, or null when sail does not serve traffic yet (BV26112903).
  Future<List<int>?> traffic(SailSite s) async {
    if (s.id == null || s.id!.isEmpty) return null;
    try {
      final r = await _http.get(Uri.parse('$sailBase/api/v1/sites/${s.id}/traffic'), headers: _headers).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body);
      final days = j is Map ? j['days'] : null;
      if (days is! List) return null;
      return [for (final d in days) d is Map ? ((d['visits'] as num?)?.toInt() ?? 0) : 0];
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>?> pages(SailSite s) async {
    if (s.id == null || s.id!.isEmpty) return null;
    try {
      final r = await _http.get(Uri.parse('$sailBase/api/v1/sites/${s.id}/pages'), headers: _headers).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body);
      final list = j is Map ? j['pages'] : j;
      return list is List ? [for (final p in list) if (p is Map) p.cast<String, dynamic>()] : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> savePage(SailSite s, Map<String, dynamic> page) async {
    try {
      final r = await _http
          .put(Uri.parse('$sailBase/api/v1/sites/${s.id}/pages'), headers: {..._headers, 'Content-Type': 'application/json'}, body: jsonEncode(page))
          .timeout(const Duration(seconds: 15));
      return r.statusCode >= 200 && r.statusCode < 300;
    } catch (_) {
      return false;
    }
  }
}

class QSailView extends StatefulWidget {
  const QSailView({super.key, this.client});
  final SailClient? client;

  @override
  State<QSailView> createState() => _QSailViewState();
}

class _QSailViewState extends State<QSailView> {
  late final SailClient _c = widget.client ?? SailClient();
  List<SailSite>? _sites;
  bool _fromTenant = false;
  final Map<String, List<SiteCheck>> _checks = {};
  final Map<String, List<int>?> _traffic = {};
  Timer? _timer;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _probeAll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final tenant = await _c.sites();
    if (!mounted) return;
    setState(() {
      _fromTenant = tenant != null && tenant.isNotEmpty;
      _sites = _fromTenant ? tenant : estateSites;
    });
    await _probeAll();
    for (final s in _sites!) {
      final t = await _c.traffic(s);
      if (mounted) setState(() => _traffic[s.host] = t);
    }
  }

  Future<void> _probeAll() async {
    final sites = _sites;
    if (sites == null) return;
    await Future.wait([
      for (final s in sites)
        _c.probe(s.host).then((r) {
          if (!mounted) return;
          setState(() {
            final l = _checks.putIfAbsent(s.host, () => []);
            l.add(r);
            if (l.length > 20) l.removeAt(0);
          });
        }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final sites = _sites;
    if (sites == null) return const Padding(padding: EdgeInsets.all(40), child: Center(child: MiniSpinner(size: 20)));
    final shown = sites.where((s) => _filter == 'all' || s.kind == _filter).toList();
    final up = sites.where((s) => _checks[s.host]?.lastOrNull?.up ?? false).length;
    final checked = sites.where((s) => _checks[s.host]?.isNotEmpty ?? false).length;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const Key('qsail'),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
        children: [
          SpaceViewLabel(space: 'QSail', destination: 'Sites', brand: headerBrandOf('sail'), status: spaceStatuses['sail']),
          _summary(sites.length, up, checked),
          const SizedBox(height: 10),
          if (!_fromTenant)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Showing the estate\'s live hosts. sail\'s tenant API opens to the app once it checks QAce ID tokens; '
                'then this list, traffic and page editing come from your tenant.',
                style: T.tiny.copyWith(color: C.text3),
              ),
            ),
          Row(children: [
            for (final f in const ['all', 'site', 'portal'])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(f == 'all' ? 'All ${sites.length}' : f == 'site' ? 'Sites' : 'Portals'),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
              ),
          ]),
          const SizedBox(height: 10),
          for (final s in shown) _siteCard(s),
        ],
      ),
    );
  }

  /// BI26112930: QSail opens on the shared dashboard. The square is what answers, down beneath; beside it the
  /// average response time and the slowest host; the strip is sites, portals and not yet checked; then hosts by engine
  /// and response time by host.
  Widget _summary(int total, int up, int checked) {
    final sites = _sites ?? const <SailSite>[];
    final down = checked - up;
    final last = {for (final s in sites) if (_checks[s.host]?.isNotEmpty ?? false) s.host: _checks[s.host]!.last};
    final answered = last.values.where((c) => c.up).toList();
    final avgMs = answered.isEmpty ? 0.0 : answered.fold<int>(0, (a, c) => a + c.ms) / answered.length;
    final slowest = last.entries.where((e) => e.value.up).fold<MapEntry<String, SiteCheck>?>(null, (m, e) => m == null || e.value.ms > m.value.ms ? e : m);
    final byEngine = <String, int>{};
    for (final s in sites) {
      byEngine[s.engine] = (byEngine[s.engine] ?? 0) + 1;
    }
    final ms = {for (final e in last.entries) if (e.value.up) e.key: e.value.ms};
    return SpaceDashboard(
      layout: DashLayout.banner,
      key: const Key('qsail-dashboard'),
      hero: DashHero(
        main: DashStat(label: 'answering', value: up.toDouble(), icon: Icons.public_rounded, color: C.greenBright, sub: '$total sites and portals'),
        second: DashStat(label: 'down', value: down < 0 ? 0 : down.toDouble(), icon: Icons.cloud_off_rounded, color: down > 0 ? C.red : C.greenBright),
      ),
      side: [
        DashStat(label: 'average response', value: avgMs, format: (v) => answered.isEmpty ? '-' : '${v.round()} ms', icon: Icons.speed_rounded,
            color: const Color(0xFF58A6FF)),
        DashStat(label: 'slowest', value: (slowest?.value.ms ?? 0).toDouble(), format: (v) => slowest == null ? '-' : '${v.round()} ms',
            icon: Icons.hourglass_bottom_rounded, color: C.amber, sub: slowest?.key),
      ],
      tri: [
        DashStat(label: 'sites', value: sites.where((s) => !s.isPortal).length.toDouble(), color: C.text),
        DashStat(label: 'portals', value: sites.where((s) => s.isPortal).length.toDouble(), color: const Color(0xFFBC8CFF)),
        DashStat(label: 'not checked', value: (total - checked).toDouble(), color: C.text3),
      ],
      blocks: [
        DashBlock(title: 'Hosts by engine', accent: C.greenBright, child: DashBreakdown(items: byEngine)),
        DashBlock(title: 'Response time, ms', accent: C.amber, child: DashBreakdown(items: ms, max: 8)),
      ],
    );
  }

  Widget _siteCard(SailSite s) {
    final checks = _checks[s.host] ?? const <SiteCheck>[];
    final last = checks.isEmpty ? null : checks.last;
    final stateColor = last == null ? C.text3 : last.up ? C.greenBright : last.status == 0 ? C.red : C.amber;
    final stateText = last == null ? 'checking' : last.up ? '${last.status} · ${last.ms} ms' : last.status == 0 ? 'no answer' : '${last.status}';
    final traffic = _traffic[s.host];
    return Container(
      key: Key('qsail-site-${s.host}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: stateColor, shape: BoxShape.circle)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.name, style: T.body2.copyWith(color: C.text, fontWeight: FontWeight.w700)),
              Text(s.host, style: T.tiny.copyWith(color: C.text3)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: (s.isPortal ? C.cyan : C.greenBright).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(s.kind.toUpperCase(),
                style: T.label.copyWith(fontSize: 8.5, color: s.isPortal ? C.cyan : C.greenBright, letterSpacing: 0.8)),
          ),
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (a) {
              if (a == 'open') launchUrl(Uri.https(s.host, '/'), mode: LaunchMode.externalApplication);
              if (a == 'edit') _editPages(s);
              if (a == 'check') _probeOne(s);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'open', child: Text('Open the site')),
              PopupMenuItem(value: 'edit', child: Text('Edit pages')),
              PopupMenuItem(value: 'check', child: Text('Check now')),
            ],
          ),
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('STATE', style: T.label.copyWith(fontSize: 8.5, color: C.text3)),
              const SizedBox(height: 2),
              Text(stateText, style: T.small.copyWith(color: stateColor, fontWeight: FontWeight.w600)),
            ]),
          ),
          SizedBox(width: 110, height: 26, child: CustomPaint(painter: _Spark([for (final c in checks) c.up ? c.ms.toDouble() : -1], C.greenBright))),
          const SizedBox(width: 14),
          SizedBox(
            width: 90,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('TRAFFIC', style: T.label.copyWith(fontSize: 8.5, color: C.text3)),
              const SizedBox(height: 2),
              traffic == null
                  ? Text('not yet', style: T.small.copyWith(color: C.text3))
                  : Text('${traffic.fold<int>(0, (a, b) => a + b)} visits', style: T.small.copyWith(color: C.text, fontWeight: FontWeight.w600)),
            ]),
          ),
        ]),
      ]),
    );
  }

  Future<void> _probeOne(SailSite s) async {
    final r = await _c.probe(s.host);
    if (!mounted) return;
    setState(() => _checks.putIfAbsent(s.host, () => []).add(r));
    toast(context, r.up ? '${s.host} answered ${r.status} in ${r.ms} ms' : '${s.host}: ${r.status == 0 ? 'no answer' : r.status}');
  }

  Future<void> _editPages(SailSite s) async {
    final pages = await _c.pages(s);
    if (!mounted) return;
    await showCenteredCard<void>(
      context: context,
      builder: (ctx) => _PagesCard(site: s, pages: pages, client: _c),
    );
  }
}

class _PagesCard extends StatefulWidget {
  const _PagesCard({required this.site, required this.pages, required this.client});
  final SailSite site;
  final List<Map<String, dynamic>>? pages;
  final SailClient client;
  @override
  State<_PagesCard> createState() => _PagesCardState();
}

class _PagesCardState extends State<_PagesCard> {
  Map<String, dynamic>? _open;
  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (_open != null)
            IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: () => setState(() => _open = null)),
          Expanded(child: Text(_open == null ? 'Pages · ${widget.site.name}' : 'Edit ${_open!['slug'] ?? ''}', style: T.title)),
          IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
        ]),
        const SizedBox(height: 8),
        if (pages == null)
          Text(
            widget.site.id == null
                ? '${widget.site.host} is not in your sail tenant yet. Once it is, its pages are edited here.'
                : 'sail did not let the app read this site\'s pages yet; editing opens once sail checks QAce ID tokens.',
            style: T.body2.copyWith(color: C.text3),
          )
        else if (_open == null)
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final p in pages)
                ListTile(
                  title: Text('${p['title'] ?? p['slug'] ?? 'Untitled'}'),
                  subtitle: Text('/${p['slug'] ?? ''}', style: T.tiny),
                  trailing: const Icon(Icons.edit_rounded, size: 18),
                  onTap: () => setState(() {
                    _open = p;
                    _title.text = '${p['title'] ?? ''}';
                    _body.text = '${p['body'] ?? p['content'] ?? ''}';
                  }),
                ),
            ]),
          )
        else ...[
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Title')),
          const SizedBox(height: 8),
          Flexible(
            child: TextField(
              controller: _body,
              maxLines: 12,
              minLines: 6,
              decoration: const InputDecoration(labelText: 'Content', alignLabelWithHint: true, border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _saving
                ? null
                : () async {
                    setState(() => _saving = true);
                    final ok = await widget.client.savePage(widget.site, {..._open!, 'title': _title.text, 'body': _body.text});
                    if (!context.mounted) return;
                    setState(() => _saving = false);
                    toast(context, ok ? 'Published to ${widget.site.host}' : 'sail did not take the change', error: !ok);
                    if (ok) Navigator.pop(context);
                  },
            child: Text(_saving ? 'Publishing…' : 'Publish'),
          ),
        ],
      ]),
    );
  }
}

/// A small line of response times; a failed check is a red tick at the bottom.
class _Spark extends CustomPainter {
  _Spark(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final ok = values.where((v) => v >= 0);
    final maxV = ok.isEmpty ? 1.0 : ok.reduce((a, b) => a > b ? a : b);
    final dx = size.width / (values.length - 1);
    final path = Path();
    var started = false;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      final x = i * dx;
      if (v < 0) {
        canvas.drawLine(Offset(x, size.height - 4), Offset(x, size.height), Paint()..color = C.red..strokeWidth = 2);
        continue;
      }
      final y = size.height - 2 - (v / maxV) * (size.height - 4);
      if (!started) {
        path.moveTo(x, y);
        started = true;
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant _Spark o) => o.values != values;
}
