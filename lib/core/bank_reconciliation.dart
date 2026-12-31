import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'accounting.dart';

class BankStatementImportPlan {
  const BankStatementImportPlan({
    required this.blockers,
    required this.importedCount,
    required this.duplicateCount,
    required this.rejectedCount,
    required this.batchId,
    this.data,
  });

  final List<String> blockers;
  final int importedCount;
  final int duplicateCount;
  final int rejectedCount;
  final String batchId;
  final Map<String, dynamic>? data;

  bool get canImport => blockers.isEmpty && importedCount > 0 && data != null;
}

class BankStatementMatchCandidate {
  const BankStatementMatchCandidate({
    required this.journalId,
    required this.journalReference,
    required this.journalDate,
    required this.entryIndex,
    required this.amount,
    required this.daysApart,
    required this.confidence,
  });

  final String journalId;
  final String journalReference;
  final String journalDate;
  final int entryIndex;
  final double amount;
  final int daysApart;
  final String confidence;
}

/// Adds valid bank statement rows as encrypted workspace records. Importing a
/// statement never posts transactions or reconciles rows automatically.
BankStatementImportPlan prepareBankStatementImport({
  required Map<String, dynamic> source,
  required List<Map<String, dynamic>> rows,
  required String batchId,
  required String sourceName,
  required String actor,
  required String Function() createId,
}) {
  final blockers = <String>[];
  if (batchId.trim().isEmpty) {
    blockers.add('The statement batch ID is missing.');
  }
  if (rows.isEmpty) blockers.add('The statement has no transaction rows.');
  if (blockers.isNotEmpty) {
    return BankStatementImportPlan(
      blockers: blockers,
      importedCount: 0,
      duplicateCount: 0,
      rejectedCount: rows.length,
      batchId: batchId,
    );
  }

  final existing = (source['bankStatementRows'] as List? ?? const [])
      .whereType<Map>()
      .map((row) => '${row['sourceKey'] ?? ''}')
      .where((key) => key.isNotEmpty)
      .toSet();
  final seen = <String>{};
  final accepted = <Map<String, dynamic>>[];
  var duplicates = 0;
  var rejected = 0;
  for (final raw in rows) {
    final day = _day(raw['date']);
    final description = '${raw['description'] ?? ''}'.trim();
    final reference = '${raw['reference'] ?? ''}'.trim();
    final debitText = '${raw['debit'] ?? ''}'.trim();
    final creditText = '${raw['credit'] ?? ''}'.trim();
    final debit = debitText.isEmpty ? 0.0 : _statementAmount(debitText);
    final credit = creditText.isEmpty ? 0.0 : _statementAmount(creditText);
    final amountValue = _statementAmount(raw['amount']);
    final hasSeparateSides =
        '${raw['debit'] ?? ''}'.trim().isNotEmpty ||
        '${raw['credit'] ?? ''}'.trim().isNotEmpty;
    final validSides = hasSeparateSides
        ? debit != null && credit != null && (debit == 0 || credit == 0)
        : amountValue != null;
    final amount = hasSeparateSides
        ? credit!.abs() - debit!.abs()
        : amountValue ?? double.nan;
    final balanceText = '${raw['balance'] ?? ''}'.trim();
    final balance = balanceText.isEmpty ? null : _statementAmount(balanceText);
    if (day == null ||
        description.isEmpty ||
        !validSides ||
        !amount.isFinite ||
        amount == 0 ||
        (balanceText.isNotEmpty && balance == null)) {
      rejected++;
      continue;
    }
    final normalizedDescription = description.toLowerCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final normalizedReference = reference.toLowerCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final sourceKey = sha256
        .convert(
          utf8.encode(
            [
              day,
              normalizedReference,
              normalizedDescription,
              _money(amount).toStringAsFixed(2),
              balance == null ? '' : _money(balance).toStringAsFixed(2),
            ].join('|'),
          ),
        )
        .toString();
    if (existing.contains(sourceKey) || !seen.add(sourceKey)) {
      duplicates++;
      continue;
    }
    accepted.add({
      'id': createId(),
      'statementBatchId': batchId,
      'sourceKey': sourceKey,
      'sourceName': sourceName,
      'date': day,
      'description': description,
      'reference': reference,
      'amount': _money(amount),
      if (balance != null) 'balance': _money(balance),
      'status': 'Unmatched',
      'importedAt': DateTime.now().toIso8601String(),
      'importedBy': actor,
    });
  }

  if (accepted.isEmpty) {
    return BankStatementImportPlan(
      blockers: [
        if (rejected > 0) 'No valid statement rows were found.',
        if (rejected == 0 && duplicates > 0)
          'Every valid statement row was already imported.',
      ],
      importedCount: 0,
      duplicateCount: duplicates,
      rejectedCount: rejected,
      batchId: batchId,
    );
  }
  final draft = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final target =
      draft.putIfAbsent('bankStatementRows', () => <dynamic>[]) as List;
  target.insertAll(0, accepted);
  final batches =
      draft.putIfAbsent('bankStatementBatches', () => <dynamic>[]) as List;
  batches.insert(0, {
    'id': batchId,
    'sourceName': sourceName,
    'importedCount': accepted.length,
    'duplicateCount': duplicates,
    'rejectedCount': rejected,
    'importedAt': DateTime.now().toIso8601String(),
    'importedBy': actor,
  });
  return BankStatementImportPlan(
    blockers: const [],
    importedCount: accepted.length,
    duplicateCount: duplicates,
    rejectedCount: rejected,
    batchId: batchId,
    data: draft,
  );
}

/// Suggests exact-value Bank-ledger journal lines close to the statement date.
/// It never marks a suggestion reconciled until the user confirms it.
List<BankStatementMatchCandidate> suggestBankStatementMatches(
  Map data, {
  required String statementRowId,
  String bankAccount = 'Bank',
  int dateToleranceDays = 7,
}) {
  final rows = (data['bankStatementRows'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final row = rows.where((candidate) => candidate['id'] == statementRowId);
  if (row.length != 1 || row.single['status'] == 'Reconciled') return const [];
  final target = row.single;
  final day = _parseDay('${target['date'] ?? ''}');
  final amount = _statementAmount(target['amount']);
  if (day == null || amount == null || amount == 0) return const [];
  final usedLines = <String>{
    for (final candidate in rows)
      if (candidate['status'] == 'Reconciled' &&
          '${candidate['matchedJournalId'] ?? ''}'.isNotEmpty)
        '${candidate['matchedJournalId']}|${candidate['matchedEntryIndex']}',
  };
  final query = '${target['reference'] ?? ''} ${target['description'] ?? ''}'
      .toLowerCase();
  final matches = <({BankStatementMatchCandidate candidate, bool reference})>[];
  for (final rawJournal in data['journals'] as List? ?? const []) {
    if (rawJournal is! Map ||
        rawJournal['legacyImported'] == true ||
        rawJournal['sourceType'] == 'bankStatement') {
      continue;
    }
    final journalId = '${rawJournal['id'] ?? ''}';
    if (journalId.isEmpty) continue;
    final journalDate = _parseDay('${rawJournal['date'] ?? ''}');
    if (journalDate == null) continue;
    final daysApart = journalDate.difference(day).inDays.abs();
    if (daysApart > dateToleranceDays) continue;
    final journalText =
        '${rawJournal['reference'] ?? ''} ${rawJournal['sourceVoucherNumber'] ?? ''}'
            .toLowerCase();
    final referenceMatch =
        '${target['reference'] ?? ''}'.trim().isNotEmpty &&
        journalText.contains('${target['reference']}'.trim().toLowerCase());
    final descriptionMatch =
        query.trim().isNotEmpty &&
        query
            .split(RegExp(r'\s+'))
            .where((word) => word.length >= 4)
            .any(journalText.contains);
    final entryList = (rawJournal['entries'] as List? ?? const []);
    for (var index = 0; index < entryList.length; index++) {
      final entry = entryList[index];
      if (entry is! Map || entry['account'] != bankAccount) continue;
      final debit = _statementAmount(entry['debit']) ?? 0;
      final credit = _statementAmount(entry['credit']) ?? 0;
      final exactAmount = amount > 0
          ? (debit - amount).abs() <= 0.01 && credit.abs() <= 0.01
          : (credit + amount).abs() <= 0.01 && debit.abs() <= 0.01;
      if (!exactAmount || usedLines.contains('$journalId|$index')) continue;
      matches.add((
        candidate: BankStatementMatchCandidate(
          journalId: journalId,
          journalReference: '${rawJournal['reference'] ?? ''}',
          journalDate: _day(rawJournal['date']) ?? '',
          entryIndex: index,
          amount: amount.abs(),
          daysApart: daysApart,
          confidence: referenceMatch
              ? 'Reference and amount'
              : daysApart == 0
              ? 'Same date and amount'
              : descriptionMatch
              ? 'Description and amount'
              : 'Amount and nearby date',
        ),
        reference: referenceMatch,
      ));
    }
  }
  matches.sort((left, right) {
    final referenceOrder = (right.reference ? 1 : 0).compareTo(
      left.reference ? 1 : 0,
    );
    if (referenceOrder != 0) return referenceOrder;
    final dateOrder = left.candidate.daysApart.compareTo(
      right.candidate.daysApart,
    );
    if (dateOrder != 0) return dateOrder;
    return left.candidate.journalReference.compareTo(
      right.candidate.journalReference,
    );
  });
  return matches.take(8).map((match) => match.candidate).toList();
}

Map<String, dynamic> reconcileBankStatementRow({
  required Map<String, dynamic> source,
  required String statementRowId,
  required String journalId,
  required int entryIndex,
  required String bankAccount,
  required String actor,
  DateTime? reconciledAt,
}) {
  final draft = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final rows = (draft['bankStatementRows'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final rowMatches = rows.where((row) => row['id'] == statementRowId).toList();
  if (rowMatches.length != 1 || rowMatches.single['status'] == 'Reconciled') {
    throw const FormatException('Choose one unreconciled bank statement row.');
  }
  final row = rowMatches.single;
  final amount = _statementAmount(row['amount']);
  final statementDay = _parseDay('${row['date'] ?? ''}');
  final journals = (draft['journals'] as List? ?? const [])
      .whereType<Map>()
      .where((journal) => journal['id'] == journalId)
      .toList();
  if (amount == null || statementDay == null || journals.length != 1) {
    throw const FormatException(
      'The bank statement or accounting entry is missing.',
    );
  }
  final journal = journals.single;
  final journalDay = _parseDay('${journal['date'] ?? ''}');
  if (journal['legacyImported'] == true ||
      journal['sourceType'] == 'bankStatement' ||
      journalDay == null ||
      journalDay.difference(statementDay).inDays.abs() > 30) {
    throw const FormatException(
      'Choose a current accounting entry near this statement date.',
    );
  }
  final entries = (journal['entries'] as List? ?? const []);
  if (entryIndex < 0 ||
      entryIndex >= entries.length ||
      entries[entryIndex] is! Map) {
    throw const FormatException(
      'The selected bank ledger line no longer exists.',
    );
  }
  final entry = entries[entryIndex] as Map;
  final debit = _statementAmount(entry['debit']) ?? 0;
  final credit = _statementAmount(entry['credit']) ?? 0;
  final exactAmount = amount > 0
      ? entry['account'] == bankAccount &&
            (debit - amount).abs() <= 0.01 &&
            credit.abs() <= 0.01
      : entry['account'] == bankAccount &&
            (credit + amount).abs() <= 0.01 &&
            debit.abs() <= 0.01;
  if (!exactAmount) {
    throw const FormatException(
      'The selected bank entry does not match the statement amount and direction.',
    );
  }
  final alreadyUsed = rows.any(
    (candidate) =>
        candidate['status'] == 'Reconciled' &&
        candidate['matchedJournalId'] == journalId &&
        candidate['matchedEntryIndex'] == entryIndex,
  );
  if (alreadyUsed) {
    throw const FormatException('That accounting entry is already reconciled.');
  }
  final timestamp = (reconciledAt ?? DateTime.now()).toIso8601String();
  row['status'] = 'Reconciled';
  row['matchedJournalId'] = journalId;
  row['matchedEntryIndex'] = entryIndex;
  row['matchedReference'] = '${journal['reference'] ?? ''}';
  row['reconciledAt'] = timestamp;
  row['reconciledBy'] = actor;
  return draft;
}

/// Reverses a confirmed match. If the bank statement row created the voucher,
/// remove that exact generated voucher as part of the same operation.
Map<String, dynamic> unreconcileBankStatementRow({
  required Map<String, dynamic> source,
  required String statementRowId,
}) {
  final draft = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final rows = (draft['bankStatementRows'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final rowMatches = rows.where((row) => row['id'] == statementRowId).toList();
  if (rowMatches.length != 1 || rowMatches.single['status'] != 'Reconciled') {
    throw const FormatException('Choose one reconciled bank statement row.');
  }
  final row = rowMatches.single;
  final createdJournalId = '${row['createdJournalId'] ?? ''}'.trim();
  if (createdJournalId.isNotEmpty) {
    final journals = (draft['journals'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final generated = journals
        .where((journal) => journal['id'] == createdJournalId)
        .toList();
    if (generated.length != 1 ||
        generated.single['sourceType'] != 'bankStatement' ||
        generated.single['sourceId'] != statementRowId) {
      throw const FormatException(
        'The voucher created from this statement line changed. Review it before undoing reconciliation.',
      );
    }
    (draft['journals'] as List).remove(generated.single);
  }
  for (final field in const [
    'matchedJournalId',
    'matchedEntryIndex',
    'matchedReference',
    'reconciledAt',
    'reconciledBy',
    'createdJournalId',
  ]) {
    row.remove(field);
  }
  row['status'] = 'Unmatched';
  return draft;
}

Map<String, dynamic> postBankStatementCategoryJournal({
  required Map<String, dynamic> source,
  required String statementRowId,
  required String categoryAccount,
  required String actor,
  required String journalId,
  String bankAccount = 'Bank',
  DateTime? postedAt,
}) {
  final accounts = chartOfAccounts(source);
  final categoryType = accounts[categoryAccount];
  final row = (source['bankStatementRows'] as List? ?? const [])
      .whereType<Map>()
      .where((candidate) => candidate['id'] == statementRowId)
      .toList();
  if (row.length != 1 || row.single['status'] == 'Reconciled') {
    throw const FormatException('Choose one unreconciled bank statement row.');
  }
  final statement = row.single;
  final amount = _statementAmount(statement['amount']);
  if (amount == null || amount == 0) {
    throw const FormatException('The statement amount is invalid.');
  }
  final requiredType = amount > 0 ? 'Income' : 'Expense';
  if (categoryType != requiredType ||
      categoryAccount == bankAccount ||
      journalId.trim().isEmpty) {
    throw FormatException(
      'Choose a valid $requiredType account for this bank transaction.',
    );
  }
  final day = _parseDay('${statement['date'] ?? ''}');
  if (day == null) {
    throw const FormatException('The statement date is invalid.');
  }
  final total = _money(amount.abs());
  final entries = amount > 0
      ? [
          {'account': bankAccount, 'debit': total, 'credit': 0.0},
          {'account': categoryAccount, 'debit': 0.0, 'credit': total},
        ]
      : [
          {'account': categoryAccount, 'debit': total, 'credit': 0.0},
          {'account': bankAccount, 'debit': 0.0, 'credit': total},
        ];
  final draft = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final journals = draft.putIfAbsent('journals', () => <dynamic>[]) as List;
  if (journals.any((journal) => journal is Map && journal['id'] == journalId)) {
    throw const FormatException('This bank statement journal already exists.');
  }
  final timestamp = (postedAt ?? day).toIso8601String();
  journals.insert(0, {
    'id': journalId,
    'reference':
        'Bank statement · ${statement['reference'] ?? statement['description']}',
    'date': timestamp,
    'user': actor,
    'sourceType': 'bankStatement',
    'sourceId': statementRowId,
    'bankStatementRowId': statementRowId,
    'entries': entries,
  });
  final draftRow = (draft['bankStatementRows'] as List)
      .whereType<Map>()
      .singleWhere((candidate) => candidate['id'] == statementRowId);
  draftRow['status'] = 'Reconciled';
  draftRow['matchedJournalId'] = journalId;
  draftRow['matchedEntryIndex'] = amount > 0 ? 0 : 1;
  draftRow['matchedReference'] = 'Bank statement journal';
  draftRow['reconciledAt'] = timestamp;
  draftRow['reconciledBy'] = actor;
  draftRow['createdJournalId'] = journalId;
  return draft;
}

DateTime? _parseDay(dynamic raw) {
  if (raw is DateTime) return DateTime(raw.year, raw.month, raw.day);
  final text = '$raw'.trim();
  final isoDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:$|[T ].*)$')
      .firstMatch(text);
  if (isoDate != null) {
    final year = int.parse(isoDate[1]!);
    final month = int.parse(isoDate[2]!);
    final day = int.parse(isoDate[3]!);
    final iso = DateTime.tryParse(text);
    if (iso == null || iso.year != year || iso.month != month || iso.day != day) {
      return null;
    }
    return DateTime(year, month, day);
  }
  final iso = DateTime.tryParse(text);
  if (iso != null) return DateTime(iso.year, iso.month, iso.day);
  final compact = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(text);
  final dayFirst = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$')
      .firstMatch(text);
  final date = compact != null
      ? DateTime.tryParse('${compact[1]}-${compact[2]}-${compact[3]}')
      : dayFirst != null
      ? DateTime.tryParse(
          '${dayFirst[3]}-${dayFirst[2]!.padLeft(2, '0')}-${dayFirst[1]!.padLeft(2, '0')}',
        )
      : null;
  if (date == null || date.month < 1 || date.month > 12) return null;
  final expectedYear = compact != null
      ? int.parse(compact[1]!)
      : int.parse(dayFirst![3]!);
  final expectedMonth = compact != null
      ? int.parse(compact[2]!)
      : int.parse(dayFirst![2]!);
  final expectedDay = compact != null
      ? int.parse(compact[3]!)
      : int.parse(dayFirst![1]!);
  if (date.year != expectedYear ||
      date.month != expectedMonth ||
      date.day != expectedDay) {
    return null;
  }
  final canonical =
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
  return DateTime.tryParse(canonical);
}

String? _day(dynamic raw) => _parseDay(raw)?.toIso8601String().substring(0, 10);

double? _statementAmount(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) return raw.isFinite ? raw.toDouble() : null;
  var value = '$raw'.trim();
  if (value.isEmpty) return null;
  var negative = value.startsWith('(') && value.endsWith(')');
  value = value
      .replaceAll(',', '')
      .replaceAll('(', '')
      .replaceAll(')', '')
      .replaceAll('₹', '')
      .replaceAll('INR', '')
      .replaceAll(RegExp(r'\s+'), '');
  if (value.toUpperCase().endsWith('DR')) {
    negative = true;
    value = value.substring(0, value.length - 2);
  } else if (value.toUpperCase().endsWith('CR')) {
    value = value.substring(0, value.length - 2);
  }
  if (negative) value = value.replaceAll(RegExp(r'^[-+]?'), '-');
  final amount = double.tryParse(value);
  return amount != null && amount.isFinite ? amount : null;
}

double _money(double value) => (value * 100).roundToDouble() / 100;
