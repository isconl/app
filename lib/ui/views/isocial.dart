import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../widgets/space_header.dart';
import 'buffer.dart';
import 'chat_proposals.dart';
import 'circle.dart';
import 'social.dart';

/// BI26121108 (Sconl, 11 Dec 2026: "social still looks weird and incomplete in the build, complete it"). iSocial was the
/// bare people list dropped into Channels, with no header, search or rail, while every other space wears the shared
/// space layout; and its dashboard nested scrolling lists inside one another. Now it is a full space: Overview (the
/// people dashboard), People (every circle as a chip, unsorted included), From chats (the proposals to keep or dismiss)
/// and Publishing (Buffer), with Activity from the space's own log.
const isocialTabLabels = ['Overview', 'People', 'From chats', 'Publishing'];

class ISocialView extends StatelessWidget {
  const ISocialView({super.key});

  /// Search finds a person by name and opens People.
  static List<SpaceHit> hitsFor(BuildContext context) => [
        for (final p in fmt.lm(fmt.m(AppScope.of(context).store.circle.value)['people']))
          if (fmt.s(p['NAME']).isNotEmpty) SpaceHit(title: fmt.s(p['NAME']), subtitle: fmt.s(p['ROLE']), tab: 1),
      ];

  @override
  Widget build(BuildContext context) {
    final names = {
      for (final p in fmt.lm(fmt.m(AppScope.of(context).store.circle.value)['people'])) fmt.s(p['ID']): fmt.s(p['NAME']),
    };
    return SpaceView(
      space: 'isocial',
      searchHint: 'Search people',
      subtitle: 'iSocial: the people in your life, who is due a word, and what your chats said',
      hits: hitsFor,
      tabs: [
        SpaceTab(isocialTabLabels[0], const SocialView(publishing: false)),
        SpaceTab(isocialTabLabels[1], const ISocialPeople()),
        SpaceTab(isocialTabLabels[2], ChatProposalsView(names: names)),
        SpaceTab(isocialTabLabels[3], const BufferView()),
      ],
    );
  }
}

/// Circles in order of size, with Unsorted last, from the people list.
List<MapEntry<String, int>> isocialRings(List<Map<String, dynamic>> people) {
  final by = <String, int>{};
  var unsorted = 0;
  for (final p in people) {
    final r = fmt.s(p['CIRCLE']).trim();
    if (r.isEmpty || r == '-') {
      unsorted++;
    } else {
      by[r] = (by[r] ?? 0) + 1;
    }
  }
  final out = by.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  if (unsorted > 0) out.add(MapEntry(circleUnsorted, unsorted));
  return out;
}

/// iSocial > People: every circle as a chip above the people in it.
class ISocialPeople extends StatefulWidget {
  const ISocialPeople({super.key});

  @override
  State<ISocialPeople> createState() => _ISocialPeopleState();
}

class _ISocialPeopleState extends State<ISocialPeople> {
  String _ring = '';

  @override
  Widget build(BuildContext context) {
    final circle = AppScope.of(context).store.circle;
    return ListenableBuilder(
      listenable: circle,
      builder: (context, _) {
        final people = fmt.lm(fmt.m(circle.value)['people']);
        final rings = isocialRings(people);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (rings.isNotEmpty)
            SizedBox(
              height: 48,
              child: ListView(
                key: const Key('isocial-rings'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text('All · ${people.length}'), selected: _ring.isEmpty, onSelected: (_) => setState(() => _ring = '')),
                  ),
                  for (final r in rings)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('${r.key} · ${r.value}', style: r.key == circleUnsorted ? T.small.copyWith(color: C.amber) : null),
                        selected: _ring == r.key,
                        onSelected: (_) => setState(() => _ring = r.key),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(child: CircleView(key: ValueKey('isocial-people-$_ring'), ring: _ring.isEmpty ? null : _ring)),
        ]);
      },
    );
  }
}
