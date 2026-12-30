/// BI26121242 (Sconl, 12 Dec 2026): "in qfloat it would be nice to have the logos of these entities in place of icons
/// for ledger items or wherever the accounts show". Each entity maps to its own website; the logos of his banks,
/// wallets, cards and subscriptions ship with the app ([bundledLogos]); any other payee's own site icon is fetched once
/// from that site (never through a third-party favicon service, which would learn what he pays) and kept on the phone,
/// the old icon disc standing in until then or offline.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../theme.dart';

/// Payees first, then the institutions an account sits with, so "M-Pesa paid: OVH" shows OVH.
const entityDomains = <(String, String)>[
  ('anthropic', 'claude.ai'),
  ('claude', 'claude.ai'),
  ('openai', 'openai.com'),
  ('chatgpt', 'openai.com'),
  ('ovh', 'ovhcloud.com'),
  ('backblaze', 'backblaze.com'),
  ('cloudflare', 'cloudflare.com'),
  ('github', 'github.com'),
  ('google', 'google.com'),
  ('netflix', 'netflix.com'),
  ('spotify', 'spotify.com'),
  ('apple.com', 'apple.com'),
  ('uber', 'uber.com'),
  ('bolt', 'bolt.eu'),
  ('kplc', 'kplc.co.ke'),
  ('kenya power', 'kplc.co.ke'),
  ('naivas', 'naivas.online'),
  ('carrefour', 'carrefour.ke'),
  ('airtel', 'airtel.co.ke'),
  ('paypal', 'paypal.com'),
  ('mastercard', 'mastercard.com'),
  ('visa', 'visa.com'),
  ('kcb', 'kcbgroup.com'),
  ('absa', 'absa.co.ke'),
  ('equity', 'equitygroupholdings.com'),
  ('co-op', 'co-opbank.co.ke'),
  ('ncba', 'ncbagroup.com'),
  ('m-shwari', 'safaricom.co.ke'),
  ('mshwari', 'safaricom.co.ke'),
  ('fuliza', 'safaricom.co.ke'),
  ('m-pesa', 'safaricom.co.ke'),
  ('mpesa', 'safaricom.co.ke'),
  ('safaricom', 'safaricom.co.ke'),
];

final _domainInText = RegExp(r'\b([a-z0-9-]+\.)+(com|co\.ke|ke|ai|io|net|org|eu|app|dev)\b');

/// The website of the entity a piece of text names, or null.
String? entityDomain(String text) {
  final t = text.toLowerCase();
  for (final (needle, domain) in entityDomains) {
    if (t.contains(needle)) return domain;
  }
  final m = _domainInText.firstMatch(t);
  return m?.group(0);
}

/// BI26121242 (Sconl: "find all logos yourself and have them loaded into the app"): the logos bundled with the app,
/// by the domain [entityDomain] gives. Square marks, not wordmarks, since they sit in a round disc: the KCB lion, the
/// ABSA roundel, M-Pesa's M and phone; brand marks from Simple Icons (CC0) in each brand's colour. Banks' sites refuse
/// automated fetches, so their marks come from their Wikipedia infobox logos, cropped to the mark.
const bundledLogos = <String, String>{
  'kcbgroup.com': 'assets/logos/kcb.png',
  'absa.co.ke': 'assets/logos/absa.png',
  'safaricom.co.ke': 'assets/logos/mpesa.png',
  'paypal.com': 'assets/logos/paypal.svg',
  'claude.ai': 'assets/logos/claude.svg',
  'openai.com': 'assets/logos/openai.svg',
  'ovhcloud.com': 'assets/logos/ovh.svg',
  'backblaze.com': 'assets/logos/backblaze.svg',
  'cloudflare.com': 'assets/logos/cloudflare.svg',
  'github.com': 'assets/logos/github.svg',
  'google.com': 'assets/logos/google.svg',
  'netflix.com': 'assets/logos/netflix.svg',
  'spotify.com': 'assets/logos/spotify.svg',
  'apple.com': 'assets/logos/apple.svg',
  'uber.com': 'assets/logos/uber.svg',
  'airtel.co.ke': 'assets/logos/airtel.svg',
  'visa.com': 'assets/logos/visa.svg',
  'mastercard.com': 'assets/logos/mastercard.svg',
};

/// Fetched icons, in memory and on disk; a site that has none is not asked again for a week.
class LogoCache {
  LogoCache._();
  static final LogoCache instance = LogoCache._();

  /// Off in widget tests (no network there).
  @visibleForTesting
  static bool fetchEnabled = !Platform.environment.containsKey('FLUTTER_TEST');

  final Map<String, Future<Uint8List?>> _mem = {};

  Future<Uint8List?> get(String domain) => _mem[domain] ??= _load(domain);

  Future<Uint8List?> _load(String domain) async {
    if (!fetchEnabled) return null;
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/logos');
      final file = File('${dir.path}/$domain.img');
      final miss = File('${dir.path}/$domain.none');
      if (await file.exists()) return await file.readAsBytes();
      if (await miss.exists() && DateTime.now().difference(await miss.lastModified()) < const Duration(days: 7)) {
        return null;
      }
      await dir.create(recursive: true);
      for (final url in [
        'https://$domain/apple-touch-icon.png',
        'https://www.$domain/apple-touch-icon.png',
        'https://$domain/favicon.ico',
        'https://www.$domain/favicon.ico',
      ]) {
        try {
          final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 6));
          final type = r.headers['content-type'] ?? '';
          if (r.statusCode == 200 && type.startsWith('image/') && r.bodyBytes.length > 100 && r.bodyBytes.length < 300000) {
            await file.writeAsBytes(r.bodyBytes);
            return r.bodyBytes;
          }
        } catch (_) {}
      }
      await miss.writeAsString('');
    } catch (_) {}
    return null;
  }
}

/// A round logo for whatever [text] names (a payee, an account, an institution); [fallback] (the old icon disc) until
/// the logo is on the phone, or when the entity is not known.
class EntityLogo extends StatelessWidget {
  const EntityLogo({super.key, required this.text, required this.fallback, this.size = 36});
  final String text;
  final Widget fallback;
  final double size;

  @override
  Widget build(BuildContext context) {
    final domain = entityDomain(text);
    if (domain == null) return fallback;
    final asset = bundledLogos[domain];
    if (asset != null) {
      final svg = asset.endsWith('.svg');
      return Container(
        key: Key('entity-logo-$domain'),
        width: size,
        height: size,
        padding: EdgeInsets.all(svg ? size * 0.2 : size * 0.06),
        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: C.border)),
        child: ClipOval(
          child: svg ? SvgPicture.asset(asset, fit: BoxFit.contain) : Image.asset(asset, fit: BoxFit.contain),
        ),
      );
    }
    return FutureBuilder<Uint8List?>(
      future: LogoCache.instance.get(domain),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null) return fallback;
        return Container(
          key: Key('entity-logo-$domain'),
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.14),
          decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: C.border)),
          child: ClipOval(
            child: Image.memory(bytes, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
          ),
        );
      },
    );
  }
}
