import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme.dart';
import '../brand.dart';
import '../widgets/common.dart';
import '../shell.dart' show SecondaryScreen;
import 'circle.dart';
import 'leads_view.dart';

/// BI26121501 (Sconl, 14 Dec 2026): a qprow product that has a sub-tab in the shell but no native module yet.
/// QBeau (Channels) covers every kind of relationship, so it leads with his circles by ring; QTide (Work) is the CRM.
/// Both open the product itself in the in-app browser tab, the way the app grid does (BI26111903).
class ProductPane extends StatelessWidget {
  const ProductPane({super.key, required this.name, required this.host, required this.line, required this.icon, this.rings = const [], this.leads = false, this.brand = Brand.qmint, this.status, this.opens = true});

  /// BI26122543: where the product stands, shown beside its name.
  final ProductStatus? status;

  /// False while there is nothing to open there yet.
  final bool opens;

  /// BI26122186: the product's own colours.
  final Brand brand;

  /// BI26121307: QTide shows each outreach stream's leads, each with its dossier, offline.
  final bool leads;

  const ProductPane.beau({Key? key})
      : this(
          key: key,
          name: 'QBeau',
          host: 'beau.qprow.com',
          line: 'Every relationship in one place: family, friends, work and the people you are getting to know.',
          icon: Icons.favorite_rounded,
          brand: Brand.beau,
          rings: const [('family', 'Family'), ('social', 'Social'), ('professional', 'Professional')],
        );

  const ProductPane.tide({Key? key})
      : this(
          key: key,
          name: 'QTide',
          host: 'tide.qprow.com',
          line: 'Leads, outreach streams and the pipeline behind them.',
          icon: Icons.waves_rounded,
          brand: Brand.tide,
          leads: true,
        );

  /// BI26122543 (Sconl, 25 Dec 2026): QTrue takes QProw's place in Home. Its first stage is written and not live, so the
  /// pane says what it does and that it is coming, and offers nothing to tap.
  const ProductPane.qtrue({Key? key})
      : this(
          key: key,
          name: 'QTrue',
          host: 'mast.qprow.com',
          line: 'Your decisions, written as rules your team can ask. Coming soon: the first part is written and not switched on yet.',
          icon: Icons.rule_rounded,
          brand: Brand.qtrue,
          status: ProductStatus.soon,
          opens: false,
        );

  /// BI26122713 (Sconl, 27 Dec 2026): Zest is the fitness app, once called Wellpath. Nothing of it runs in this app yet.
  const ProductPane.zest({Key? key})
      : this(
          key: key,
          name: 'Zest',
          host: '',
          line: 'Fitness and healthy habits. Coming soon: there is nothing to use here yet. Your habits today are in Rhythm.',
          icon: Icons.fitness_center_rounded,
          brand: Brand.zest,
          status: ProductStatus.soon,
          opens: false,
        );

  /// BI26122713: xRope joins one tool to the next. No part of it is live yet.
  const ProductPane.rope({Key? key})
      : this(
          key: key,
          name: 'xRope',
          host: '',
          line: 'Clicks to clockwork: steps you repeat between your tools, run for you. Coming soon: there is nothing to use here yet.',
          icon: Icons.cable_rounded,
          brand: Brand.xrope,
          status: ProductStatus.soon,
          opens: false,
        );

  final String name;
  final String host;
  final String line;
  final IconData icon;

  /// Circle rings shown as rows that open that ring (ring key, label).
  final List<(String, String)> rings;

  void _open() => launchUrl(Uri.https(host, '/'), mode: LaunchMode.inAppBrowserView);

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: Key('product-pane-${name.toLowerCase()}'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
      children: [
        Panel(
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(gradient: brand.grad, borderRadius: BorderRadius.circular(Sz.rCard)),
              child: Icon(icon, color: brand.on),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(name, style: T.w600(T.body2).copyWith(color: C.text))),
                  if (status != null) ...[const SizedBox(width: 8), StatusPill(status!, brand: brand)],
                ]),
                const SizedBox(height: 2),
                Text(line, style: T.small.copyWith(color: C.text2)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        if (leads) ...[const LeadsSection(), const SizedBox(height: 10)],
        if (rings.isNotEmpty) ...[
          const SectionLabel('Circles'),
          for (final (ring, label) in rings)
            Padding(
              padding: const EdgeInsets.only(bottom: Sz.cardGap),
              child: Panel(
                key: Key('product-pane-ring-$ring'),
                onTap: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => SecondaryScreen(title: label, child: CircleView(ring: ring))),
                ),
                child: Row(children: [
                  Expanded(child: Text(label, style: T.body2.copyWith(color: C.text))),
                  const Icon(Icons.chevron_right_rounded, color: C.text3),
                ]),
              ),
            ),
          const SizedBox(height: 4),
        ],
        if (opens)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: Key('product-pane-open-${name.toLowerCase()}'),
            onPressed: _open,
            style: OutlinedButton.styleFrom(foregroundColor: brand.hi, side: BorderSide(color: brand.tint(0.5))),
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: Text('Open $name'),
          ),
        ),
      ],
    );
  }
}
