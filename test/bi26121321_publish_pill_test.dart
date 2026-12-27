import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:isconl/features/spark/screens/learning.dart';

void main() {
  test('publish date is read from the module or its manifest entry, else null', () {
    expect(modulePublishDate({'publish_date': '2027-01-05'}), DateTime(2027, 1, 5));
    expect(modulePublishDate({}, {'publishDate': '2027-01-12T00:00:00Z'}), DateTime(2027, 1, 12));
    expect(modulePublishDate({'title': 'x'}), isNull);
    expect(modulePublishDate({'publish_date': 'soon'}), isNull);
  });

  test('the label names the Tuesday, with the year only when it differs', () {
    expect(PublishDatePill.label(DateTime(2027, 1, 5), now: DateTime(2026, 12, 13)), 'Tue 5 Jan 2027');
    expect(PublishDatePill.label(DateTime(2027, 1, 5), now: DateTime(2027, 1, 1)), 'Tue 5 Jan');
  });

  testWidgets('the pill draws its date', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PublishDatePill(date: DateTime(2027, 1, 5), now: DateTime(2026, 12, 13)))));
    expect(find.byKey(const Key('module-publish-pill')), findsOneWidget);
    expect(find.text('Tue 5 Jan 2027'), findsOneWidget);
  });
}
