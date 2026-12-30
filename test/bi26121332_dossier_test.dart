// BI26121332: the DIA profile is now the dossier, read in parts and drawn as carrot and stick, inferences, sections,
// linked hold files, the stylus card and a change log.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/dossier.dart';
import 'package:isconl/ui/widgets/dossier_card.dart';

const sample = '''
# Example Person
photo: hold:people/example/photo.jpg
stylus: STYLUS-PEOPLE.md#example
updated: 2026-12-14

## Who they are
A short **prose** section.

## Carrot
- Being heard
- Stability

## Stick
- Being left out of decisions

## Inferences
- Says yes when she means later

## Files
- First chat export: hold:people/example/chat-2026-12.txt
- Photo from the visit: hold:people/example/visit.jpg

## Change log
- 2026-12-10: first read from the chat
- 2026-12-14: carrot and stick added after the call

## How he knows them
Met through work.
''';

void main() {
  test('the dossier is read in its parts', () {
    final d = parseDossier(sample);
    expect(d.photo, 'people/example/photo.jpg');
    expect(d.stylus, 'STYLUS-PEOPLE.md#example');
    expect(d.updated, '2026-12-14');
    expect(d.carrot, ['Being heard', 'Stability']);
    expect(d.stick, ['Being left out of decisions']);
    expect(d.inferences, hasLength(1));
    expect(d.files.map((f) => f.title), ['First chat export', 'Photo from the visit']);
    expect(d.files.first.path, 'people/example/chat-2026-12.txt');
    expect(d.changes.first.date, '2026-12-14', reason: 'newest first');
    expect(d.sections.map((s) => s.title), ['Who they are', 'How he knows them']);
  });

  test('an old DIA profile with only prose still reads, as sections', () {
    final d = parseDossier('## Profile\nSome text\n\n## Notes\nMore');
    expect(d.sections, hasLength(2));
    expect(d.carrot, isEmpty);
    expect(d.isEmpty, isFalse);
  });

  test('a v3 dossier: numbered sections, the card with carrot and stick, the change log', () {
    final d = parseDossier(File('test/fixtures/dossier_v3.md').readAsStringSync());
    expect(d.revision, '2, 14 Dec 2026 (session x)');
    expect(d.carrot, ['to succeed visibly', 'recognition of wins']);
    expect(d.stick, ['facing hard questions without answers', 'organising badly']);
    expect(d.glance, ['Seat: runs onboarding. [OBSERVED: call 3 Dec]', 'Register that lands: thanks first, short and warm.']);
    expect(d.sections.map((s) => s.title),
        ['EXECUTIVE SUMMARY & COGNITIVE CONTEXT', 'INDIVIDUAL PROFILE & BEHAVIORAL ARCHETYPE', 'RELATIONSHIP READ (THE NON-OBVIOUS LAYER)']);
    expect(d.sections.first.body, isNot(contains('---')));
    expect(d.changes.map((c) => c.date), ['2026-12-14', '2026-12-12']);
    expect(d.changes.first.text, 'rev 2: full rewrite.');
  });

  test('evidence tags come off the line as chips, and quietly in prose', () {
    final (line, tags) = splitEvidence('Ships fast \u2014 [OBSERVED: 2026-08-01 call] [INFERRED]');
    expect(line, 'Ships fast');
    expect(tags.map((t) => t.kind), ['observed', 'inferred']);
    expect(tags.first.detail, '2026-08-01 call');
    expect(quietEvidence('He is. [INFERRED: count of openings]'), 'He is. `inferred: count of openings`');
  });

  test('the older framework heading still reads', () {
    final d = parseDossier("# SCONL'S DYNAMIC INDIVIDUAL ANALYSIS & INTERACTION FRAMEWORK (SDIAIF)\nVersion: 3.0\n\n## 1. EXECUTIVE SUMMARY\nText");
    expect(d.sections.single.title, 'EXECUTIVE SUMMARY');
  });

  testWidgets('a v3 dossier draws its header, glance card and evidence chips', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: DossierBody(
            dossier: parseDossier(File('test/fixtures/dossier_v3.md').readAsStringSync()),
            name: 'Example Person',
            person: const {'ROLE': 'Onboarding lead', 'CIRCLE': 'Work'},
          ),
        ),
      ),
    ));
    expect(find.byKey(const Key('dossier-header')), findsOneWidget);
    expect(find.text('Onboarding lead'), findsOneWidget);
    expect(find.text('no touch yet'), findsOneWidget);
    expect(find.byKey(const Key('dossier-glance')), findsOneWidget);
    expect(find.byKey(const Key('evidence-observed')), findsOneWidget);
    expect(find.textContaining('SDIAIF'), findsNothing);
  });

  testWidgets('the dossier draws every part', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: DossierBody(dossier: parseDossier(sample).copyNoPhoto(), name: 'Example Person'))),
    ));
    expect(find.byKey(const Key('dossier-carrot')), findsOneWidget);
    expect(find.byKey(const Key('dossier-stick')), findsOneWidget);
    expect(find.byKey(const Key('dossier-inferences')), findsOneWidget);
    expect(find.byKey(const Key('dossier-files')), findsOneWidget);
    expect(find.byKey(const Key('dossier-changes')), findsOneWidget);
    expect(find.text('Stylus card'), findsOneWidget);
    expect(find.text('EP'), findsOneWidget, reason: 'initials stand in without a photo');
  });
}

extension on Dossier {
  Dossier copyNoPhoto() => Dossier(
        stylus: stylus,
        updated: updated,
        carrot: carrot,
        stick: stick,
        inferences: inferences,
        files: files,
        changes: changes,
        sections: sections,
      );
}
