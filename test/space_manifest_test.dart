import 'package:flutter/material.dart';
import 'package:isconl/ui/widgets/dashboard/space_overview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/widgets/space_header.dart';
import 'package:isconl/ui/widgets/space_manifest.dart';

void main() {
  group('spaceDestinations manifest', () {
    test('every space in manifest has exactly five destinations with Overview first and Activity last', () {
      expect(spaceDestinations.isNotEmpty, isTrue);
      for (final entry in spaceDestinations.entries) {
        expect(entry.value.length, 5, reason: '${entry.key} must have exactly 5 destinations');
        expect(entry.value.first, 'Overview', reason: '${entry.key} slot 1 must be Overview');
        expect(entry.value.last, 'Activity', reason: '${entry.key} slot 5 must be Activity');
      }
    });

    test('every manifest destination label has a corresponding icon in spaceTabIcons', () {
      for (final entry in spaceDestinations.entries) {
        for (final label in entry.value) {
          expect(spaceTabIcons.containsKey(label), isTrue,
              reason: 'label "$label" in space "${entry.key}" must have an icon in spaceTabIcons');
        }
      }
    });
  });

  group('fiveDestinations mapper', () {
    test('maps calendar tabs onto five slots; an empty Activity is the analytics day log (BI26112930)', () {
      final tabs = [
        const SpaceTab('Overview', SizedBox()),
        const SpaceTab('Equicycle', SizedBox()),
        const SpaceTab('Month', SizedBox()),
        const SpaceTab('Planner', SizedBox()),
      ];
      final mapped = fiveDestinations('calendar', tabs);
      expect(mapped.length, 5);
      // BI26112935: Planner comes before Compass; the unslotted Month keeps its name in the free slot.
      expect([for (final t in mapped) t.label], ['Overview', 'Equicycle', 'Planner', 'Month', 'Activity']);
      for (var i = 0; i < 5; i++) {
        expect(isPlannedDestination(mapped[i]), isFalse);
      }
      expect(mapped[4].body, isA<SpaceActivity>());
    });

    test('handles renames such as hub Now -> Overview', () {
      final tabs = [
        const SpaceTab('Now', SizedBox()),
        const SpaceTab('Today', SizedBox()),
        const SpaceTab('Services', SizedBox()),
      ];
      final mapped = fiveDestinations('hub', tabs);
      expect(mapped.length, 5);
      expect(mapped[0].label, 'Overview');
      expect(isPlannedDestination(mapped[0]), isFalse);
      expect(mapped[1].label, 'Today');
      expect(isPlannedDestination(mapped[1]), isFalse);
      expect(mapped[2].label, 'Notices');
      expect(isPlannedDestination(mapped[2]), isTrue);
      expect(mapped[3].label, 'Services');
      expect(isPlannedDestination(mapped[3]), isFalse);
      expect(mapped[4].label, 'Activity');
      expect(isPlannedDestination(mapped[4]), isFalse, reason: 'BI26112930: the analytics day log');
    });

    test('an empty Overview is the space\'s analytics dashboard (BI26112930)', () {
      final mapped = fiveDestinations('teams', const [SpaceTab('Health', SizedBox()), SpaceTab('People', SizedBox())]);
      expect(mapped[0].label, 'Overview');
      expect(mapped[0].body, isA<SpaceOverview>());
    });

    test('unknown space preserves its tabs unchanged', () {
      final tabs = [
        const SpaceTab('Custom1', SizedBox()),
        const SpaceTab('Custom2', SizedBox()),
      ];
      final mapped = fiveDestinations('unknown_space_xyz', tabs);
      expect(mapped, same(tabs));
    });

    test('firstRealDestination returns index of first non-planned destination', () {
      final tabs = [
        const SpaceTab('Overview', PlannedDestination(label: 'Overview', about: '')),
        const SpaceTab('WorkingTab', SizedBox()),
        const SpaceTab('Activity', PlannedDestination(label: 'Activity', about: '')),
      ];
      expect(firstRealDestination(tabs), 1);
    });
  });
}
