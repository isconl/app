// BI26121604: texts with people in the circle become a chat export for circle; numbers nobody owns never leave.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/services/sms_correspondence.dart';

void main() {
  test('one number in three spellings is one key', () {
    expect(phoneKey('0712 345 678'), '712345678');
    expect(phoneKey('+254712345678'), '712345678');
    expect(phoneKey('254-712-345-678'), '712345678');
  });

  test('texts group by the circle person who owns the number; strangers are dropped', () {
    final owners = phoneOwners([
      {'PERSON_ID': 'P7', 'KIND': 'phone', 'VALUE': '+254712345678'},
      {'PERSON_ID': 'P7', 'KIND': 'email', 'VALUE': 'x@y.z'},
      {'PERSON_ID': 'self', 'KIND': 'phone', 'VALUE': '+254700000001'},
    ], {'P7': 'Joel Otieno'});
    final t = DateTime(2026, 12, 16, 8, 4);
    final threads = threadsByPerson([
      SmsText(address: '0712345678', body: 'Morning, call at 10?', at: t, outgoing: false),
      SmsText(address: '+254712345678', body: 'Yes,\nsee you', at: t.add(const Duration(minutes: 1)), outgoing: true),
      SmsText(address: '0799000111', body: 'a stranger', at: t, outgoing: false),
    ], owners);
    expect(threads.keys, ['Joel Otieno']);
    expect(chatExport('Joel Otieno', threads['Joel Otieno']!),
        '16/12/2026, 08:04 - Joel Otieno: Morning, call at 10?\n16/12/2026, 08:05 - You: Yes, see you\n');
  });
}
