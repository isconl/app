import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:isconl/features/spark/data/learning_activity.dart';
import 'package:isconl/features/spark/screens/ispark_dashboard.dart';

void main() {
  test('a course bar takes its track colour; only the top five are drawn', () {
    const tracks = {
      'corporate-mandate': TrackInfo('corporate-mandate', 'Corporate and mandate', 0xFF58A6FF),
      'identity-self': TrackInfo('identity-self', 'Identity', 0xFFDB61A2),
    };
    final order = ['identity-self', 'corporate-mandate'];
    expect(courseBarColor(tracks, order, 'corporate-mandate'), const Color(0xFF58A6FF));
    expect(courseBarColor(tracks, order, 'identity-self'), const Color(0xFFDB61A2));
    expect(kCourseBarsShown, 5);
  });

  test('stats keep each course track', () {
    final s = LearningStats.compute(sessions: const [], now: DateTime(2026, 12, 13), courseTrack: const {'c1': 't1'});
    expect(s.courseTrack['c1'], 't1');
  });

  test('the five most recently read courses are drawn, newest first', () {
    ActivitySession sess(String c, int day) => ActivitySession(
        course: c, file: 'm1', title: 't', kind: 'read',
        started: DateTime(2026, 12, day, 9), ended: DateTime(2026, 12, day, 9, 30), activeMs: 30 * 60000);
    final s = LearningStats.compute(
      sessions: [for (var i = 1; i <= 7; i++) sess('c$i', i)],
      now: DateTime(2026, 12, 13),
    );
    expect(recentCourses(s, 5).map((e) => e.key).toList(), ['c7', 'c6', 'c5', 'c4', 'c3']);
  });
}
