// Runs before every test file. sqflite starts a real ten second "database is locked" warning timer on each query; under
// a widget test's fake clock a slow run left it pending, and hub_signals, hub_date_clock and study_reader failed at random.
import 'dart:async';

// ignore: depend_on_referenced_packages
import 'package:sqflite_common/utils/utils.dart' as sqflite;

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  sqflite.lockWarningDuration = null;
  await testMain();
}
