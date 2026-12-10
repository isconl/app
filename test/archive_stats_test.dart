import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/accounts_data.dart';
import 'package:isconl/data/hold_data.dart';
import 'package:isconl/ui/views/hold_space.dart';

// BI26121007 and BI26121009: archive buckets, the no-quota stats line, and unread AI seats.
void main() {
  test('archive folders group into their buckets', () {
    expect(holdBucketOf('october-cold-002'), 'october-cold');
    expect(holdBucketOf('certificates-20261210'), 'certificates');
    expect(holdBucketOf('recording-20261203_1338_wabba_call_v1_0_0'), 'recordings');
    expect(holdBucketOf('20261204_0918_recording_v1_0_0'), 'recordings');
    expect(holdBucketOf('phone-oppo-cph2591'), 'phone backups');
    expect(holdBucketOf('photos-2019'), 'photos-2019');
  });

  test('archive usage has no quota and reads as totals', () {
    const u = HoldUsage(quotaBytes: 0, usedBytes: 2000, metered: false, fileCount: 12, photos: 9, videos: 1);
    expect(u.fraction, 0);
    expect(holdArchiveLine(u), contains('12 files'));
    expect(holdArchiveLine(u), contains('9 photos'));
  });

  test('a seat with no reading is unread, not available', () {
    const unread = AiSeat(account: 'a@x.com', provider: 'agy', status: 'available');
    const read = AiSeat(account: 'b@x.com', provider: 'agy', status: 'available', fiveHourPct: 10);
    expect(unread.shownStatus, 'unread');
    expect(read.shownStatus, 'available');
    expect(seatQuotaLine(unread, DateTime(2026, 12, 10)), contains('No reading'));
  });

  test('a retiring sign-up carries its checklist', () {
    final s = SignUp.from({'service': 'Google Photos', 'address': 'x@y.com', 'status': 'retiring', 'retire': {'hold_snapshot': 'a696e0e1'}});
    expect(s.retiring, isTrue);
    expect(s.retire['hold_snapshot'], 'a696e0e1');
  });
}
