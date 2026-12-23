import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/nav_structure.dart';
import 'package:isconl/ui/views/channel_subs.dart';
import 'package:isconl/ui/widgets/sidebar_rail.dart';

/// navGroups is a hand-duplicated copy of shell.dart's MenuSheet taxonomy
/// (deliberately, per the hub refactor canvas - see sidebar_rail.dart's own
/// header). Hand-duplicated lists drift and typo; these are the mechanical
/// checks that would catch it.
void main() {
  final allItems = navGroups.expand((g) => g.items).toList();

  test('every nav item id is unique', () {
    final ids = allItems.map((i) => i.id).toList();
    expect(ids.toSet().length, ids.length,
        reason: 'duplicate ids: ${ids.where((id) => ids.where((x) => x == id).length > 1).toSet()}');
  });

  test('every nav group has at least one item', () {
    for (final g in navGroups) {
      expect(g.items, isNotEmpty, reason: '${g.label} has no items');
    }
  });

  test('findNavItem resolves every id declared in navGroups', () {
    for (final item in allItems) {
      expect(findNavItem(item.id).id, item.id);
    }
  });

  test('findNavItem finds settings (SidebarRail\'s Settings button depends on this)', () {
    expect(findNavItem('settings').label, 'Settings');
  });

  test('every item builder constructs without throwing', () {
    for (final item in allItems) {
      expect(() => item.builder(), returnsNormally, reason: item.id);
    }
  });

  test('BI26122360: the web menu is the app: five spaces of five, then the Settings folds', () {
    expect(navGroups.take(5).map((g) => g.label), ['Home', 'Channels', 'Work', 'Personal', 'Systems']);
    expect(navGroups.take(5).map((g) => g.label), appSpaceLabels);
    for (var i = 0; i < 5; i++) {
      expect(navGroups[i].items.map((x) => x.label), subLabelsOf(i), reason: navGroups[i].label);
      expect(navGroups[i].items, hasLength(5), reason: navGroups[i].label);
    }
    expect(navGroups.skip(5).every((g) => g.label.startsWith('Settings · ')), true);
    expect(channelOrder.map((c) => c.label), subLabelsOf(1));
  });

  test('views folded into another one still open by address', () {
    for (final a in navAliases) {
      expect(tryNavItem(a.$1)?.label, a.$2);
      expect(allItems.any((i) => i.id == a.$1), false, reason: '${a.$1} has no menu line of its own');
    }
  });
}
