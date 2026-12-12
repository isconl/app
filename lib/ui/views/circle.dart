import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../../util/markdown.dart';
import '../shell.dart' show ShellAppBar;
import '../widgets/circle_depth_widgets.dart';
import '../widgets/common.dart';
import 'social.dart' show SocialView;

/// The ring name that lists people in no circle.
const circleUnsorted = 'Unsorted';

/// People, by ring or full flat roster. Cards show cadence state; detail
/// view has the DIA profile, interactions, reachout suggestion, and native
/// contact actions.
class CircleView extends StatelessWidget {
  const CircleView({super.key, this.ring});
  final String? ring;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return SnapshotView(
      snapshot: services.store.circle,
      builder: (context, data) {
        final allPeople = fmt.lm(fmt.m(data)['people']);
        // BI26121108: due follows the same rhythm the iSocial dashboard uses, and Unsorted lists people in no circle.
        final now = DateTime.now();
        for (final p in allPeople) {
          p['dueIn'] = SocialView.dueInOf(p, now);
        }
        final people = ring == null || ring!.isEmpty || ring!.toLowerCase() == 'all'
            ? allPeople
            : ring == circleUnsorted
                ? allPeople.where((p) => fmt.s(p['CIRCLE']).trim().isEmpty || fmt.s(p['CIRCLE']).trim() == '-').toList()
                : allPeople
                    .where((p) =>
                        fmt.s(p['CIRCLE']).toLowerCase() == ring!.toLowerCase())
                    .toList();
        if (people.isEmpty) {
          return EmptyState(
            ring == null ? 'No contacts yet' : 'No one in $ring yet',
            'People appear here as the vault learns your circle.',
            icon: Icons.group_rounded,
          );
        }
        // due first, then by name
        people.sort((a, b) {
          final da = fmt.i(a['dueIn'], 9999);
          final db = fmt.i(b['dueIn'], 9999);
          if (da != db) return da.compareTo(db);
          return fmt.s(a['NAME']).compareTo(fmt.s(b['NAME']));
        });
        // BI26121218 (Sconl, 12 Dec 2026): those closest to him as wide horizontal tiles, everyone else as square tiles,
        // three to a row; any tile opens the person's dossier.
        final (close, others) = splitByCloseness(people);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (close.isNotEmpty) ...[
              const SectionLabel('Closest'),
              for (final person in close)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _PersonTile(person: person),
                ),
            ],
            if (others.isNotEmpty) ...[
              if (close.isNotEmpty) const SectionLabel('Everyone else'),
              for (var r = 0; r < others.length; r += 3)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (var i = r; i < r + 3; i++) ...[
                        if (i > r) const SizedBox(width: 8),
                        Expanded(child: i < others.length ? _PersonSquare(person: others[i]) : const SizedBox()),
                      ],
                    ]),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// BI26121218: how close a person is, highest first. Family and inner circles lead, then close friends and personal,
/// then anyone touched in the last two weeks; an explicit CLOSENESS number (0 to 100) wins when present.
int closenessOf(Map<String, dynamic> p, {DateTime? now}) {
  final explicit = fmt.i(p['CLOSENESS'], -1);
  if (explicit >= 0) return explicit;
  final g = '${fmt.s(p['CIRCLE'])} ${fmt.s(p['GROUP'])}'.toLowerCase();
  var score = 0;
  if (g.contains('family') || g.contains('inner')) {
    score = 90;
  } else if (g.contains('close') || g.contains('friend') || g.contains('personal')) {
    score = 70;
  } else if (g.contains('work') || g.contains('wabba') || g.contains('viva') || g.contains('business')) {
    score = 40;
  }
  final last = DateTime.tryParse(fmt.s(p['lastTouch']));
  if (last != null) {
    final days = (now ?? DateTime.now()).difference(last).inDays;
    if (days <= 14) {
      score += 15;
    } else if (days <= 60) {
      score += 5;
    }
  }
  return score;
}

/// The closest (score 70 and up, at most 8, closest first) and everyone else, in the order given.
(List<Map<String, dynamic>>, List<Map<String, dynamic>>) splitByCloseness(List<Map<String, dynamic>> people, {DateTime? now}) {
  final scored = [for (final p in people) (p, closenessOf(p, now: now))];
  final close = [for (final x in scored) if (x.$2 >= 70) x]..sort((a, b) => b.$2.compareTo(a.$2));
  final top = [for (final x in close.take(8)) x.$1];
  final rest = [for (final p in people) if (!top.contains(p)) p];
  return (top, rest);
}

/// BI26121218: the dossier lines a person (or lead) row carries, in reading order, empty ones left out. Leads from tide
/// (PI26121210) bring SUMMARY, RESEARCH and the rest under these same names.
List<(String, String)> dossierFields(Map<String, dynamic> p) {
  const keys = [
    ('Summary', ['SUMMARY', 'BIO', 'ABOUT']),
    ('How we know each other', ['MET', 'HOW_MET', 'CONTEXT']),
    ('Company', ['COMPANY', 'ORG', 'ORGANISATION']),
    ('Location', ['LOCATION', 'CITY', 'COUNTRY']),
    ('Interests', ['INTERESTS']),
    ('Research', ['RESEARCH', 'DOSSIER']),
    ('Notes', ['NOTES', 'NOTE']),
  ];
  final out = <(String, String)>[];
  for (final k in keys) {
    for (final f in k.$2) {
      final v = fmt.s(p[f]).trim();
      if (v.isNotEmpty && v != '-') {
        out.add((k.$1, v));
        break;
      }
    }
  }
  return out;
}

String _initials(String name) => name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();

/// BI26121218: a square tile for people outside the closest: avatar, name, role, and a due dot.
class _PersonSquare extends StatelessWidget {
  const _PersonSquare({required this.person});
  final Map<String, dynamic> person;

  @override
  Widget build(BuildContext context) {
    final name = fmt.s(person['NAME']);
    final dueIn = person['dueIn'];
    final overdue = dueIn != null && fmt.i(dueIn, 999) <= 0;
    return Panel(
      key: Key('person-square-${fmt.s(person['ID'])}'),
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonScreen(person: person))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(clipBehavior: Clip.none, children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: C.surface, shape: BoxShape.circle, border: Border.all(color: C.border)),
            alignment: Alignment.center,
            child: Text(_initials(name), style: T.mono.copyWith(color: C.text2, fontWeight: FontWeight.w500)),
          ),
          if (overdue)
            Positioned(right: -1, top: -1, child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: C.amber, shape: BoxShape.circle))),
        ]),
        const SizedBox(height: 8),
        Text(name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: T.w500(T.small)),
        if (fmt.s(person['ROLE']).isNotEmpty)
          Text(fmt.s(person['ROLE']), maxLines: 1, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: T.tiny.copyWith(color: C.text3)),
      ]),
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.person});
  final Map<String, dynamic> person;

  @override
  Widget build(BuildContext context) {
    final dueIn = person['dueIn'];
    final overdue = dueIn != null && fmt.i(dueIn, 999) <= 0;
    final name = fmt.s(person['NAME']);
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PersonScreen(person: person)),
      ),
      child: Row(
        children: [
          _avatar(name),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: T.w500(T.body2)),
                const SizedBox(height: 2),
                Text(
                  [
                    fmt.s(person['ROLE']),
                    if (fmt.s(person['lastTouch']).isNotEmpty)
                      'touched ${fmt.ago(person['lastTouch'])}',
                  ].where((x) => x.isNotEmpty).join(' · '),
                  style: T.monoSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (dueIn != null)
            Badge2(
              overdue ? 'due now' : 'in ${fmt.i(dueIn)}d',
              color: overdue ? C.amberBg : C.surface,
              textColor: overdue ? C.amber : C.text3,
            ),
        ],
      ),
    );
  }

  Widget _avatar(String name) {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: C.greenBg,
        shape: BoxShape.circle,
        border: Border.all(color: C.greenDim.withValues(alpha: 0.5)),
      ),
      alignment: Alignment.center,
      child: Text(initials,
          style: T.mono.copyWith(
              color: C.greenBright, fontWeight: FontWeight.w500)),
    );
  }
}

class PersonScreen extends StatefulWidget {
  const PersonScreen({super.key, required this.person});
  final Map<String, dynamic> person;

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final id = fmt.s(widget.person['ID']);
      if (id.isEmpty || !fmt.b(widget.person['hasDia'])) return;
      final services = AppScope.of(context);
      final snap = services.store
          .detail('dia', id, '/api/circle/dia?id=$id');
      snap.hydrate().then((_) {
        if (mounted && snap.value == null && services.sync.online) {
          snap.refresh();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final person = widget.person;
    final id = fmt.s(person['ID']);
    final name = fmt.s(person['NAME']);
    final recent = fmt.lm(person['recent']);
    final reachout = fmt.m(person['reachout']);

    return Scaffold(
      appBar: ShellAppBar(title: name, showBrand: false),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(name, style: T.title)),
                      Badge2(fmt.s(person['CIRCLE']),
                          color: C.greenBg, textColor: C.greenBright),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (fmt.s(person['ROLE']).isNotEmpty)
                    KvRow('Role', fmt.s(person['ROLE'])),
                  if (fmt.s(person['GROUP']).isNotEmpty)
                    KvRow('Group', fmt.s(person['GROUP'])),
                  if (fmt.s(person['CHANNEL']).isNotEmpty)
                    KvRow('Channel', fmt.s(person['CHANNEL'])),
                  if (fmt.s(person['CADENCE']).isNotEmpty)
                    KvRow('Cadence', fmt.s(person['CADENCE'])),
                  KvRow('Last touch',
                      fmt.s(person['lastTouch']).isEmpty
                          ? 'never'
                          : fmt.ago(person['lastTouch'])),
                  const SizedBox(height: 10),
                  // Native actions: dial / message apps via the channel field.
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _openChannel(person),
                        icon: const Icon(Icons.send_rounded, size: 15),
                        label: const Text('Reach out'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _touchSheet(context, id),
                        icon: const Icon(Icons.handshake_rounded, size: 15),
                        label: const Text('Log touch'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (reachout.isNotEmpty &&
                fmt.s(reachout['why']).isNotEmpty) ...[
              const SectionLabel('Why reach out now'),
              Panel(
                color: C.greenBg2,
                borderColor: C.greenDim.withValues(alpha: 0.4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fmt.s(reachout['why']), style: T.body2),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        if (fmt.s(reachout['urgency']).isNotEmpty)
                          Badge2(fmt.s(reachout['urgency']),
                              color: C.amberBg, textColor: C.amber),
                        if (fmt.s(reachout['channel']).isNotEmpty)
                          Badge2(fmt.s(reachout['channel'])),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            // BI26100507: the message written for them (copy it, send it yourself), their tags, and their folder.
            ReachoutCard(personId: id, fallbackChannel: fmt.s(person['CHANNEL'])),
            PersonTagsCard(
              personId: id,
              tags: _personTags(person),
              onChanged: () => AppScope.of(context).store.circle.refresh(),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: CreateFolderButton(personId: id, name: name, circle: fmt.s(person['CIRCLE']), met: fmt.s(person['MET'])),
              ),
            ),
            // BI26121218: the dossier: who they are, how he knows them, what is known and researched, kept on the phone.
            if (dossierFields(person).isNotEmpty) ...[
              const SectionLabel('Dossier'),
              Panel(
                key: const Key('person-dossier'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final f in dossierFields(person)) ...[
                    Text(f.$1.toUpperCase(), style: T.label.copyWith(color: C.text3, fontSize: 10, letterSpacing: 0.8)),
                    const SizedBox(height: 2),
                    Text(f.$2, style: T.body2),
                    const SizedBox(height: 10),
                  ],
                ]),
              ),
            ],
            if (recent.isNotEmpty) ...[
              const SectionLabel('Recent interactions'),
              Panel(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (var idx = 0; idx < recent.length && idx < 8; idx++) ...[
                      if (idx > 0) const Divider(),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: Sz.pad, vertical: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(fmt.shortDate(recent[idx]['DATE']),
                                    style: T.monoSmall
                                        .copyWith(color: C.greenBright)),
                                const SizedBox(width: 8),
                                if (fmt
                                    .s(recent[idx]['CHANNEL'])
                                    .isNotEmpty)
                                  Badge2(fmt.s(recent[idx]['CHANNEL'])),
                              ],
                            ),
                            if (fmt.s(recent[idx]['SUMMARY']).isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(fmt.s(recent[idx]['SUMMARY']),
                                  style: T.small.copyWith(color: C.text2)),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (fmt.b(person['hasDia'])) ...[
              const SectionLabel('DIA profile'),
              _DiaCard(personId: id),
            ],
          ],
        ),
      ),
    );
  }

  /// The console's rule: the TAGS column, else the GROUP, split on commas, never the ring itself.
  static List<String> _personTags(Map<String, dynamic> p) {
    final raw = (fmt.s(p['TAGS']).isNotEmpty && fmt.s(p['TAGS']) != '-') ? fmt.s(p['TAGS']) : (fmt.s(p['GROUP']) != '-' ? fmt.s(p['GROUP']) : '');
    final ring = fmt.s(p['CIRCLE']);
    return [for (final t in raw.split(',')) if (t.trim().isNotEmpty && t.trim() != ring) t.trim()];
  }

  /// Open the person's preferred channel natively.
  Future<void> _openChannel(Map<String, dynamic> person) async {
    final channel = fmt.s(person['CHANNEL']).toLowerCase();
    final note = fmt.s(person['NOTE']);
    // Phone numbers sometimes live in the note/channel columns.
    final phoneMatch =
        RegExp(r'(\+?\d[\d\s-]{7,})').firstMatch('$channel $note');
    Uri? uri;
    if (channel.contains('whatsapp') && phoneMatch != null) {
      uri = Uri.parse(
          'https://wa.me/${phoneMatch.group(1)!.replaceAll(RegExp(r'[^\d]'), '')}');
    } else if (channel.contains('mail')) {
      final mail = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+').firstMatch(note);
      if (mail != null) uri = Uri.parse('mailto:${mail.group(0)}');
    } else if (phoneMatch != null) {
      uri = Uri.parse(
          'tel:${phoneMatch.group(1)!.replaceAll(RegExp(r'[^\d+]'), '')}');
    }
    if (uri == null) {
      if (mounted) {
        toast(context,
            'No contact handle on file - log a touch instead.');
      }
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _touchSheet(BuildContext context, String id) {
    final summary = TextEditingController();
    final next = TextEditingController();
    var channel = 'whatsapp';
    final services = AppScope.of(context);
    return showFormSheet(
      context,
      title: 'Log touch',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Segmented(
              label: 'Channel',
              options: const ['whatsapp', 'call', 'in-person', 'email'],
              value: channel,
              onChanged: (v) => setSheet(() => channel = v),
            ),
            Field(
                label: 'What happened?',
                controller: summary,
                maxLines: 3,
                autofocus: true),
            Field(label: 'Next step (optional)', controller: next),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                final res = await services.mutations.logTouch(
                  personId: id,
                  channel: channel,
                  summary: summary.text.trim(),
                  next: next.text.trim(),
                );
                if (!context.mounted) return;
                if (!res.ok) {
                  toast(context, res.error!, error: true);
                } else if (res.queued) {
                  toast(context, 'Touch logged - queued for sync');
                }
              },
              child: const Text('Log'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiaCard extends StatelessWidget {
  const _DiaCard({required this.personId});
  final String personId;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final snap = services.store
        .detail('dia', personId, '/api/circle/dia?id=$personId');
    return ListenableBuilder(
      listenable: snap,
      builder: (context, _) {
        final content = fmt.s(fmt.m(snap.value)['content']);
        if (content.isEmpty) {
          return Panel(
            child: Row(
              children: [
                if (snap.loading) const MiniSpinner(),
                if (snap.loading) const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    snap.loading
                        ? 'Loading profile…'
                        : 'Profile loads when online, then stays cached '
                            'for offline reading.',
                    style: T.small,
                  ),
                ),
                if (!snap.loading)
                  TextButton(
                      onPressed: () => snap.refresh(),
                      child: const Text('Load')),
              ],
            ),
          );
        }
        return Panel(child: Markdown(content));
      },
    );
  }
}

/// Flat contacts roster (all circles, no filter).
class ContactsView extends StatelessWidget {
  const ContactsView({super.key});

  @override
  Widget build(BuildContext context) => const CircleView();
}

