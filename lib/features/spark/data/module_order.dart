import '../../../util/fmt.dart' as fmt;

/// The module's own number from its file name (`20261206_..._module_07_hand_over_v5_0_0.md` is 7), or null.
int? moduleNumberOf(String file) {
  final m = RegExp(r'(?:^|_)module_(\d{1,3})(?:_|\.|$)').firstMatch(file);
  return m == null ? null : int.tryParse(m.group(1)!);
}

/// Where a module is read in its course. BI26122682 (Sconl, 26 Dec 2026: module 3 came last): one rule for every list,
/// "next" button and download, so the order never depends on the date a module was written.
///
/// The server's `sortKey` first: it is the module's number times 1000, and a module placed after another takes a value in
/// between, so new ones fit in without renumbering. With no `sortKey` (an older copy on the phone), the same value is
/// worked out here from the file name and `placeAfter`. Last, a plain position for courses whose files carry no number.
int moduleReadingOrder(Map<String, dynamic> lesson) {
  if (lesson['sortKey'] != null) return fmt.i(lesson['sortKey']);
  final number = moduleNumberOf(fmt.s(lesson['file']).split('/').last);
  final after = fmt.s(lesson['placeAfter']);
  if (after == 'end') return 1000000 + (number ?? 999);
  final slot = int.tryParse(after);
  if (slot != null) return slot * 1000 + 500 + (number ?? 499);
  if (number != null) return number * 1000;
  for (final k in const ['position', 'SEQ', 'seq', 'order']) {
    if (lesson[k] != null) return fmt.i(lesson[k]) * 1000;
  }
  return 999000;
}

/// [lessons] in reading order, as a new list. Ties go by file name (the date, then the number): Dart's own sort does not
/// keep equal items in place past 32 of them.
List<Map<String, dynamic>> orderedModules(List<Map<String, dynamic>> lessons) => [...lessons]..sort((a, b) {
    final byOrder = moduleReadingOrder(a).compareTo(moduleReadingOrder(b));
    return byOrder != 0 ? byOrder : fmt.s(a['file']).compareTo(fmt.s(b['file']));
  });
