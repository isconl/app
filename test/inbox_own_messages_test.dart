// BI26121217 (Sconl, 12 Dec 2026): his messages on the right, theirs on the left, even from imported chats.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/ui/views/inbox_threads.dart';

void main() {
  test('own messages by direction, flag, name, "You" or address', () {
    expect(isOwnMessage({'DIRECTION': 'out'}), isTrue);
    expect(isOwnMessage({'FROM_ME': true}), isTrue);
    expect(isOwnMessage({'SENDER': 'Sconl Peter'}), isTrue);
    expect(isOwnMessage({'SENDER': 'You'}), isTrue);
    expect(isOwnMessage({'SENDER': 'Sconl Peter <sconl.vv@gmail.com>'}), isTrue);
    expect(isOwnMessage({'SENDER': 'Joel'}), isFalse);
    expect(isOwnMessage({'DIRECTION': 'in'}), isFalse);
  });

  test('a pasted chat splits into one message per line, each on its side, in order', () {
    final m = {
      'ID': 'x1',
      'CHANNEL': 'whatsapp',
      'RECEIVED_AT': '2026-12-11T20:00:00.000Z',
      'SENDER': 'Joel',
      'BODY': '[12/11/26, 9:01 PM] Joel: are we on for tomorrow\n'
          '[12/11/26, 9:03 PM] Sconl Peter: yes, 10am\nI will bring the deck\n'
          '[12/11/26, 9:04 PM] Joel: great',
    };
    final rows = threadRows([m]);
    expect(rows.length, 3);
    expect(rows.map((r) => r.outbound), [false, true, false]);
    expect(rows[1].message['BODY'], 'yes, 10am\nI will bring the deck');
  });

  test('a plain body stays one message', () {
    final rows = threadRows([
      {'ID': 'a', 'BODY': 'hello\nsecond line', 'SENDER': 'Joel', 'RECEIVED_AT': '2026-12-11T20:00:00Z'}
    ]);
    expect(rows.length, 1);
    expect(rows.single.outbound, isFalse);
  });
}
