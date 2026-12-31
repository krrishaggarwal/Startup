import 'dart:convert';

import 'cost_centres.dart';

const defaultChartOfAccounts = <Map<String, String>>[
  {'name': 'Cash', 'type': 'Asset'},
  {'name': 'Bank', 'type': 'Asset'},
  {'name': 'Accounts receivable', 'type': 'Asset'},
  {'name': 'Supplier advances', 'type': 'Asset'},
  {'name': 'Inventory', 'type': 'Asset'},
  {'name': 'GST input CGST', 'type': 'Asset'},
  {'name': 'GST input SGST', 'type': 'Asset'},
  {'name': 'GST input IGST', 'type': 'Asset'},
  {'name': 'GST input unclassified', 'type': 'Asset'},
  {'name': 'Accounts payable', 'type': 'Liability'},
  {'name': 'Customer advances', 'type': 'Liability'},
  {'name': 'GST output CGST', 'type': 'Liability'},
  {'name': 'GST output SGST', 'type': 'Liability'},
  {'name': 'GST output IGST', 'type': 'Liability'},
  {'name': 'GST output unclassified', 'type': 'Liability'},
  {'name': 'Opening balance', 'type': 'Equity'},
  {'name': 'Sales', 'type': 'Income'},
  {'name': 'Sales returns', 'type': 'Income'},
  {'name': 'Cost of goods sold', 'type': 'Expense'},
  {'name': 'Inventory adjustment', 'type': 'Expense'},
  {'name': 'Purchase price variance', 'type': 'Expense'},
  {'name': 'Interest income', 'type': 'Income'},
  {'name': 'Interest expense', 'type': 'Expense'},
  {'name': 'Foreign exchange gain', 'type': 'Income'},
  {'name': 'Foreign exchange loss', 'type': 'Expense'},
];

const accountTypes = <String>[
  'Asset',
  'Liability',
  'Equity',
  'Income',
  'Expense',
];

Map<String, String> chartOfAccounts(Map data) {
  final chart = <String, String>{
    for (final account in defaultChartOfAccounts)
      account['name']!: account['type']!,
  };
  for (final raw in (data['chartOfAccounts'] as List? ?? const [])) {
    if (raw is! Map) continue;
    final name = '${raw['name'] ?? ''}'.trim();
    final type = '${raw['type'] ?? ''}';
    if (name.isNotEmpty && accountTypes.contains(type)) {
      chart.putIfAbsent(name, () => type);
    }
  }
  for (final journal in (data['journals'] as List? ?? const []).where(
    (journal) => journal['legacyImported'] != true,
  )) {
    for (final entry in (journal['entries'] as List? ?? const [])) {
      if (entry is! Map) continue;
      final name = '${entry['account'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      chart.putIfAbsent(
        name,
        () => name.startsWith('Expense · ')
            ? 'Expense'
            : name.startsWith('GST output') ||
                  name == 'Accounts payable' ||
                  name == 'Customer advances'
            ? 'Liability'
            : name.startsWith('Sales')
            ? 'Income'
            : name == 'Opening balance'
            ? 'Equity'
            : 'Asset',
      );
    }
  }
  return chart;
}

class ManualJournalResult {
  const ManualJournalResult(this.data, this.total);
  final Map<String, dynamic> data;
  final double total;
}

ManualJournalResult createManualJournal(
  Map<String, dynamic> source, {
  required String reference,
  required DateTime date,
  required List<Map<String, dynamic>> entries,
  required String actor,
  required String id,
}) {
  final description = reference.trim();
  if (description.isEmpty) {
    throw const FormatException('Enter a journal description or reference.');
  }
  if (entries.length < 2) {
    throw const FormatException('A journal needs at least two account lines.');
  }
  final chart = chartOfAccounts(source);
  final validAccounts = chart.keys.toSet();
  var debits = 0.0;
  var credits = 0.0;
  final cleanEntries = <Map<String, dynamic>>[];
  for (final entry in entries) {
    final account = '${entry['account'] ?? ''}'.trim();
    final debit = _amount(entry['debit']);
    final credit = _amount(entry['credit']);
    if (!validAccounts.contains(account)) {
      throw FormatException('Choose an account from the chart: $account.');
    }
    if (!debit.isFinite ||
        !credit.isFinite ||
        debit < 0 ||
        credit < 0 ||
        (debit > 0 && credit > 0) ||
        (debit == 0 && credit == 0)) {
      throw FormatException('Enter a positive debit or credit for $account.');
    }
    final roundedDebit = _money(debit);
    final roundedCredit = _money(credit);
    final rawAllocations = (entry['costAllocations'] as List? ?? const []);
    final accountType = chart[account];
    if (rawAllocations.isNotEmpty &&
        accountType != 'Income' &&
        accountType != 'Expense') {
      throw FormatException(
        'Cost centres can only be assigned to income or expense account $account.',
      );
    }
    final costAllocations = validateCostAllocations(
      source,
      rawAllocations,
      roundedDebit > 0 ? roundedDebit : roundedCredit,
    );
    debits += roundedDebit;
    credits += roundedCredit;
    cleanEntries.add({
      'account': account,
      'debit': roundedDebit,
      'credit': roundedCredit,
      if (costAllocations.isNotEmpty) 'costAllocations': costAllocations,
    });
  }
  debits = _money(debits);
  credits = _money(credits);
  if ((debits - credits).abs() > 0.009) {
    throw const FormatException('Journal debits and credits must balance.');
  }

  final data = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final timestamp = date.toIso8601String();
  data.putIfAbsent('journals', () => <dynamic>[]);
  (data['journals'] as List).insert(0, {
    'id': id,
    'reference': description,
    'date': timestamp,
    'user': actor,
    'manual': true,
    'entries': cleanEntries,
  });
  return ManualJournalResult(data, debits);
}

double _amount(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('$value'.replaceAll(',', '').trim()) ?? double.nan;

double _money(double amount) => (amount * 100).roundToDouble() / 100;
