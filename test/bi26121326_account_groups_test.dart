import 'package:flutter_test/flutter_test.dart';

import 'package:isconl/services/ledger_tools.dart';

void main() {
  test('accounts group as Banks (Checking, Savings), Mobile money, Cards, Business, Other', () {
    expect(accountGroup({'NAME': 'Bank savings', 'TYPE': 'bank'}), ('Banks', 'Savings'));
    expect(accountGroup({'NAME': 'Current', 'TYPE': 'bank'}), ('Banks', 'Checking'));
    expect(accountGroup({'NAME': 'M-Pesa', 'TYPE': 'mobile'}), ('Mobile money', ''));
    expect(accountGroup({'NAME': 'M-Shwari', 'TYPE': '-'}), ('Mobile money', ''));
    expect(accountGroup({'NAME': 'Multicurrency', 'TYPE': 'prepaid card'}), ('Cards', ''));
    expect(accountGroup({'NAME': 'Shop', 'TYPE': 'till'}), ('Business', 'Tills'));
    expect(accountGroup({'NAME': 'Firm account', 'TYPE': 'bank', 'OWNER': 'Example Ltd'}), ('Business', 'Accounts'));
    expect(accountGroup({'NAME': 'Jar', 'TYPE': 'cash'}), ('Other', ''));
  });

  test('groups come in their fixed order, ledger order kept inside', () {
    final g = groupAccounts([
      {'NAME': 'Shop', 'TYPE': 'till'},
      {'NAME': 'M-Pesa', 'TYPE': 'mobile'},
      {'NAME': 'Bank A', 'TYPE': 'bank savings'},
      {'NAME': 'Bank B', 'TYPE': 'bank'},
    ]);
    expect(g.map((e) => e.$1).toList(), ['Banks', 'Mobile money', 'Business']);
    expect(g.first.$2.map((e) => e.$1).toList(), ['Savings', 'Checking']);
  });
}
