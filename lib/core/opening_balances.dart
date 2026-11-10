/// A parsed ledger opening balance. Debit balances are positive; credit
/// balances are negative so party balances follow the app's accounting sign.
class OpeningBalanceValue {
  const OpeningBalanceValue({
    required this.amount,
    required this.side,
    required this.isValid,
  });

  final double amount;
  final String side;
  final bool isValid;

  double get signedAmount => side == 'Cr' ? -amount : amount;
}

/// Parses amounts such as `1,250 Dr`, `1250.00 Cr`, `-1250`, or `1,250`.
/// A side column or Dr/Cr suffix takes precedence; an explicit negative value
/// without a side means credit. Unmarked positive values use the source's
/// normal side for that ledger type.
OpeningBalanceValue parseOpeningBalanceValue(
  String raw, {
  String? side,
  required String defaultSide,
}) {
  final fallbackSide = _normalizeSide(defaultSide);
  if (fallbackSide == null) {
    throw ArgumentError.value(defaultSide, 'defaultSide', 'Use Dr or Cr.');
  }

  final rawText = raw.trim();
  final sideText = side?.trim() ?? '';
  if (sideText.isNotEmpty && _normalizeSide(sideText) == null) {
    return const OpeningBalanceValue(
      amount: double.nan,
      side: 'Invalid',
      isValid: false,
    );
  }
  if (rawText.isEmpty) {
    return OpeningBalanceValue(
      amount: 0,
      side: _normalizeSide(sideText) ?? fallbackSide,
      isValid: true,
    );
  }

  final sideTokens = RegExp(
    r'\b(?:dr|debit|cr|credit)\b',
    caseSensitive: false,
  ).allMatches(rawText).map((match) => _normalizeSide(match.group(0)!)).toSet();
  if (sideTokens.contains(null) || sideTokens.length > 1) {
    return const OpeningBalanceValue(
      amount: double.nan,
      side: 'Invalid',
      isValid: false,
    );
  }
  final inlineSide = sideTokens.firstOrNull;
  final columnSide = _normalizeSide(sideText);
  if (inlineSide != null && columnSide != null && inlineSide != columnSide) {
    return const OpeningBalanceValue(
      amount: double.nan,
      side: 'Invalid',
      isValid: false,
    );
  }

  final amountMatches = RegExp(r'[+-]?\s*\d[\d,]*(?:\.\d+)?')
      .allMatches(rawText)
      .toList();
  if (amountMatches.length != 1) {
    return const OpeningBalanceValue(
      amount: double.nan,
      side: 'Invalid',
      isValid: false,
    );
  }
  final amountText = amountMatches.single
      .group(0)!
      .replaceAll(',', '')
      .replaceAll(RegExp(r'\s+'), '');
  final parsedAmount = double.tryParse(amountText);
  if (parsedAmount == null || !parsedAmount.isFinite) {
    return const OpeningBalanceValue(
      amount: double.nan,
      side: 'Invalid',
      isValid: false,
    );
  }
  final isParenthesizedNegative =
      rawText.startsWith('(') && rawText.endsWith(')');
  final inferredSide = parsedAmount < 0 || isParenthesizedNegative
      ? 'Cr'
      : null;
  final resolvedSide = columnSide ?? inlineSide ?? inferredSide ?? fallbackSide;
  if (inferredSide != null &&
      (columnSide != null || inlineSide != null) &&
      resolvedSide != inferredSide) {
    return const OpeningBalanceValue(
      amount: double.nan,
      side: 'Invalid',
      isValid: false,
    );
  }
  return OpeningBalanceValue(
    amount: parsedAmount.abs(),
    side: resolvedSide,
    isValid: true,
  );
}

/// Handles spreadsheet exports that put debit and credit opening amounts in
/// separate columns. Both sides must be valid and cannot both be non-zero.
OpeningBalanceValue parseOpeningBalanceColumns({
  required String amount,
  String? side,
  String? debit,
  String? credit,
  required String defaultSide,
}) {
  final debitText = debit?.trim() ?? '';
  final creditText = credit?.trim() ?? '';
  if (debitText.isEmpty && creditText.isEmpty) {
    return parseOpeningBalanceValue(
      amount,
      side: side,
      defaultSide: defaultSide,
    );
  }
  if (amount.trim().isNotEmpty) {
    return const OpeningBalanceValue(
      amount: double.nan,
      side: 'Invalid',
      isValid: false,
    );
  }
  final debitValue = parseOpeningBalanceValue(debitText, defaultSide: 'Dr');
  final creditValue = parseOpeningBalanceValue(creditText, defaultSide: 'Cr');
  if (!debitValue.isValid ||
      !creditValue.isValid ||
      debitValue.side != 'Dr' ||
      creditValue.side != 'Cr' ||
      (debitValue.amount > 0 && creditValue.amount > 0)) {
    return const OpeningBalanceValue(
      amount: double.nan,
      side: 'Invalid',
      isValid: false,
    );
  }
  final signedAmount = debitValue.amount - creditValue.amount;
  final columnSide = side?.trim() ?? '';
  final explicitSide = columnSide.isEmpty ? null : _normalizeSide(columnSide);
  final resolvedSide = signedAmount < 0 ? 'Cr' : 'Dr';
  if ((columnSide.isNotEmpty && explicitSide == null) ||
      (signedAmount != 0 &&
          explicitSide != null &&
          explicitSide != resolvedSide)) {
    return const OpeningBalanceValue(
      amount: double.nan,
      side: 'Invalid',
      isValid: false,
    );
  }
  return OpeningBalanceValue(
    amount: signedAmount.abs(),
    side: resolvedSide,
    isValid: true,
  );
}

/// Returns a balanced opening journal for a customer or supplier balance.
/// Customer advances and supplier advances use their respective control
/// accounts instead of being misclassified as receivables or payables.
List<Map<String, dynamic>> contactOpeningBalanceEntries({
  required String contactType,
  required double signedBalance,
}) {
  if (!signedBalance.isFinite ||
      (contactType != 'Customer' && contactType != 'Supplier')) {
    throw const FormatException('Invalid contact opening balance.');
  }
  final amount = signedBalance.abs();
  if (amount == 0) return const [];
  final debitAccount = switch ((contactType, signedBalance.isNegative)) {
    ('Customer', false) => 'Accounts receivable',
    ('Customer', true) => 'Opening balance',
    ('Supplier', false) => 'Supplier advances',
    ('Supplier', true) => 'Opening balance',
    _ => throw const FormatException('Invalid contact type.'),
  };
  final creditAccount = switch ((contactType, signedBalance.isNegative)) {
    ('Customer', false) => 'Opening balance',
    ('Customer', true) => 'Customer advances',
    ('Supplier', false) => 'Opening balance',
    ('Supplier', true) => 'Accounts payable',
    _ => throw const FormatException('Invalid contact type.'),
  };
  return [
    {'account': debitAccount, 'debit': amount, 'credit': 0.0},
    {'account': creditAccount, 'debit': 0.0, 'credit': amount},
  ];
}

String? _normalizeSide(String value) => switch (value.trim().toLowerCase()) {
  'dr' || 'debit' || 'debit balance' || 'debit side' => 'Dr',
  'cr' || 'credit' || 'credit balance' || 'credit side' => 'Cr',
  _ => null,
};
