import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/tally_xml_import.dart';

void main() {
  test('Tally XML party master import preserves credit limits', () {
    const source = '''
<ENVELOPE>
  <BODY>
    <DATA>
      <COLLECTION>
        <LEDGER NAME="Buyer">
          <PARENT>Sundry Debtors</PARENT>
          <OPENINGBALANCE>25.00 Dr</OPENINGBALANCE>
          <CREDITLIMIT>5000.00</CREDITLIMIT>
        </LEDGER>
      </COLLECTION>
    </DATA>
  </BODY>
</ENVELOPE>
''';

    final rows = parseTallyMasterRows(source, importType: 'Customers');

    expect(rows.first.last, 'Credit limit');
    expect(rows.last.last, '5000.00');
  });
}
