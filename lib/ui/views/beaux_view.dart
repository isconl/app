import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_scope.dart';
import '../../theme.dart';
import '../../util/fmt.dart' as fmt;
import '../brand.dart';
import '../shell.dart' show SecondaryScreen;
import '../widgets/common.dart';
import 'circle.dart';
import 'social.dart' show SocialView;

/// BI26122351 (Sconl, 23 Dec 2026: "Let us have Beaux as the last subtabs in the channels... In the app I call it
/// Beaux, but the product is QBeau, do build out the app interface here"). Beaux is QBeau inside the app: every
/// relationship by ring, who is due a touch, and the people closest to due, all from the circle snapshot, so it
/// works offline. QBeau itself opens from the foot of the view.
class BeauxView extends StatelessWidget {
  const BeauxView({super.key, this.now});

  /// For tests: the clock the due counts read.
  final DateTime Function()? now;

  static const rings = [('family', 'Family', Icons.home_rounded), ('social', 'Social', Icons.groups_rounded), ('professional', 'Professional', Icons.work_rounded)];

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return SnapshotView(
      snapshot: services.store.circle,
      builder: (context, data) {
        final t = (now ?? DateTime.now)();
        final people = fmt.lm(fmt.m(data)['people']);
        int? due(Map<String, dynamic> p) => SocialView.dueInOf(p, t);
        final dueNow = people.where((p) => (due(p) ?? 1) <= 0).length;
        final soon = [...people.where((p) => due(p) != null)]..sort((a, b) => due(a)!.compareTo(due(b)!));
        // SnapshotView scrolls and pads the page; Beaux is the column inside it.
        return Column(
          key: const Key('beaux-view'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: C.greenBg, borderRadius: BorderRadius.circular(Sz.rCard)),
                child: const Icon(Icons.favorite_rounded, color: C.green),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Text('Beaux', style: T.title), const SizedBox(width: 8), const StatusPill(ProductStatus.owner, brand: Brand.beau)]),
                  Text('QBeau · ${people.length} people · $dueNow due a touch',
                      key: const Key('beaux-summary'), style: T.small.copyWith(color: C.text2)),
                ]),
              ),
            ]),
            const SizedBox(height: Sz.gap),
            const SectionLabel('Rings'),
            Row(children: [
              for (final (i, (ring, label, icon)) in rings.indexed) ...[
                if (i > 0) const SizedBox(width: Sz.gap),
                Expanded(
                  child: Panel(
                    key: Key('beaux-ring-$ring'),
                    onTap: () => Navigator.push<void>(context,
                        MaterialPageRoute(builder: (_) => SecondaryScreen(title: label, child: CircleView(ring: ring)))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(icon, size: 18, color: C.green),
                      const SizedBox(height: 6),
                      Text('${people.where((p) => fmt.s(p['CIRCLE']).toLowerCase() == ring).length}', style: T.title),
                      Text(label, style: T.small.copyWith(color: C.text2)),
                    ]),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: Sz.gap),
            const SectionLabel('Closest to due'),
            if (soon.isEmpty)
              Text('No one has a rhythm set yet.', style: T.small.copyWith(color: C.text3))
            else
              for (final p in soon.take(6))
                Padding(
                  padding: const EdgeInsets.only(bottom: Sz.gap),
                  child: Panel(
                    key: Key('beaux-person-${fmt.s(p['ID'])}'),
                    child: Row(children: [
                      Expanded(child: Text(fmt.s(p['NAME']), style: T.body2.copyWith(color: C.text))),
                      Text(_dueLabel(due(p)!), style: T.small.copyWith(color: due(p)! <= 0 ? C.amber : C.text3)),
                    ]),
                  ),
                ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('beaux-open-qbeau'),
                onPressed: () => launchUrl(Uri.https('beau.qprow.com', '/'), mode: LaunchMode.inAppBrowserView),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open QBeau'),
              ),
            ),
          ],
        );
      },
    );
  }

  static String _dueLabel(int d) => d < 0 ? '${-d}d overdue' : d == 0 ? 'due today' : 'in ${d}d';
}
