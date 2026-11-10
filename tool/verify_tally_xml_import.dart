import 'package:startup_app/core/tally_xml_import.dart';

void main() {
  const xml = '''
<ENVELOPE><BODY><DATA><TALLYMESSAGE>
  <STOCKITEM NAME="Wheat"><NAME>Wheat</NAME><PARENT>Grains</PARENT>
    <PARTNO>WH-01</PARTNO><BASEUNITS>kg</BASEUNITS>
    <OPENINGBALANCE>12.5 kg</OPENINGBALANCE><OPENINGVALUE>1000</OPENINGVALUE>
    <GSTDETAILS.LIST><IGSTRATE>5</IGSTRATE><GSTHSNCODE>1001</GSTHSNCODE></GSTDETAILS.LIST>
  </STOCKITEM>
  <LEDGER NAME="Customer A"><NAME>Customer A</NAME><PARENT>Sundry Debtors</PARENT>
    <LEDGERPHONE>9000000000</LEDGERPHONE><STATENAME>Delhi</STATENAME>
    <OPENINGBALANCE>500.00 Dr</OPENINGBALANCE>
  </LEDGER>
  <LEDGER NAME="Customer Advance"><NAME>Customer Advance</NAME><PARENT>Sundry Debtors</PARENT>
    <OPENINGBALANCE>75.00 Cr</OPENINGBALANCE>
  </LEDGER>
  <LEDGER NAME="Supplier A"><NAME>Supplier A</NAME><PARENT>Sundry Creditors</PARENT>
    <OPENINGBALANCE>125.00 Cr</OPENINGBALANCE>
  </LEDGER>
  <LEDGER NAME="Supplier Advance"><NAME>Supplier Advance</NAME><PARENT>Sundry Creditors</PARENT>
    <OPENINGBALANCE>10.00 Dr</OPENINGBALANCE>
  </LEDGER>
</TALLYMESSAGE></DATA></BODY></ENVELOPE>
''';
  final products = parseTallyMasterRows(xml, importType: 'Products');
  if (products.length != 2 ||
      products[1][0] != 'Wheat' ||
      products[1][1] != 'WH-01' ||
      products[1][6] != '12.50' ||
      products[1][8] != '5.00') {
    throw StateError('Tally stock item was not parsed correctly: $products');
  }
  final customers = parseTallyMasterRows(xml, importType: 'Customers');
  if (customers.length != 3 ||
      customers[1][0] != 'Customer A' ||
      customers[1][4] != '07' ||
      customers[1][5] != '500.00' ||
      customers[1][6] != 'Dr' ||
      customers[2][0] != 'Customer Advance' ||
      customers[2][5] != '75.00' ||
      customers[2][6] != 'Cr') {
    throw StateError('Tally customer ledger was not parsed: $customers');
  }
  final suppliers = parseTallyMasterRows(xml, importType: 'Suppliers');
  if (suppliers.length != 3 ||
      suppliers[1][0] != 'Supplier A' ||
      suppliers[1][5] != '125.00' ||
      suppliers[1][6] != 'Cr' ||
      suppliers[2][0] != 'Supplier Advance' ||
      suppliers[2][5] != '10.00' ||
      suppliers[2][6] != 'Dr') {
    throw StateError('Tally supplier ledger was not filtered: $suppliers');
  }
  print(
    'Verified Tally stock items, customer/supplier groups, and opening balances.',
  );
}
