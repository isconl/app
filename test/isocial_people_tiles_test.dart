// BI26121218 (Sconl, 12 Dec 2026): closest people wide, everyone else square, every tile a dossier.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/circle.dart';

void main() {
  final now = DateTime(2026, 12, 12);
  test('family and inner lead, the rest stay in their order', () {
    final people = [
      {'ID': 'a', 'NAME': 'Ann', 'CIRCLE': 'Work'},
      {'ID': 'b', 'NAME': 'Mum', 'CIRCLE': 'Family'},
      {'ID': 'c', 'NAME': 'Cleo', 'CIRCLE': 'Close friends', 'lastTouch': '2026-12-10'},
      {'ID': 'd', 'NAME': 'Dan', 'CIRCLE': ''},
      {'ID': 'e', 'NAME': 'Eve', 'CLOSENESS': 95},
    ];
    final (close, rest) = splitByCloseness(people, now: now);
    expect(close.map((p) => p['ID']), ['e', 'b', 'c']);
    expect(rest.map((p) => p['ID']), ['a', 'd']);
  });

  test('dossier lines come in reading order and skip blanks', () {
    final f = dossierFields({'SUMMARY': 'Founder', 'NOTES': '-', 'COMPANY': 'Acme', 'RESEARCH': 'Raised a seed round'});
    expect(f.map((x) => x.$1), ['Summary', 'Company', 'Research']);
  });
}
