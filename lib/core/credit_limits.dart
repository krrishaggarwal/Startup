/// Credit exposure helpers shared by transaction creation and contact profiles.
///
/// A zero or missing credit limit means unlimited credit. Customer receivables
/// are positive balances; supplier payables are negative balances.
class CreditLimitAssessment {
  const CreditLimitAssessment({
    required this.limit,
    required this.currentExposure,
    required this.projectedExposure,
  });

  final double? limit;
  final double currentExposure;
  final double projectedExposure;

  bool get exceedsLimit => limit != null && projectedExposure > limit! + 0.005;

  double? get availableCredit => limit == null
      ? null
      : (limit! - projectedExposure).clamp(0.0, double.infinity);
}

CreditLimitAssessment assessPartyCreditLimit(
  Map contact, {
  required double additionalOutstanding,
}) {
  if (!additionalOutstanding.isFinite || additionalOutstanding < 0) {
    throw const FormatException('Credit exposure must be a valid amount.');
  }
  final type = '${contact['type'] ?? ''}';
  if (type != 'Customer' && type != 'Supplier') {
    throw const FormatException('Choose a valid customer or supplier.');
  }
  final balance = _parseFiniteAmount(
    contact['balance'] ?? 0,
    'contact balance',
  );
  final rawLimit = contact['creditLimit'];
  final parsedLimit = rawLimit == null || '$rawLimit'.trim().isEmpty
      ? 0.0
      : _parseFiniteAmount(rawLimit, 'credit limit');
  if (parsedLimit < 0) {
    throw const FormatException('Credit limit cannot be negative.');
  }

  final currentExposure = type == 'Customer'
      ? (balance > 0 ? balance : 0.0)
      : (balance < 0 ? -balance : 0.0);
  final projectedBalance = type == 'Customer'
      ? balance + additionalOutstanding
      : balance - additionalOutstanding;
  final projectedExposure = type == 'Customer'
      ? (projectedBalance > 0 ? projectedBalance : 0.0)
      : (projectedBalance < 0 ? -projectedBalance : 0.0);
  if (!currentExposure.isFinite || !projectedExposure.isFinite) {
    throw const FormatException(
      'Credit exposure is outside the supported range.',
    );
  }

  return CreditLimitAssessment(
    limit: parsedLimit == 0 ? null : parsedLimit,
    currentExposure: currentExposure,
    projectedExposure: projectedExposure,
  );
}

double contactCreditLimit(Map contact) {
  final raw = contact['creditLimit'];
  final parsed = raw == null || '$raw'.trim().isEmpty
      ? 0.0
      : double.tryParse('$raw') ?? 0.0;
  return parsed.isFinite && parsed > 0 ? parsed : 0.0;
}

double contactCreditExposure(Map contact) {
  final raw = contact['balance'];
  final balance = raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0.0;
  if (!balance.isFinite) return 0.0;
  return contact['type'] == 'Supplier'
      ? (balance < 0 ? -balance : 0.0)
      : (balance > 0 ? balance : 0.0);
}

double _parseFiniteAmount(dynamic value, String label) {
  final parsed = value is num ? value.toDouble() : double.tryParse('$value');
  if (parsed == null || !parsed.isFinite) {
    throw FormatException('Enter a valid $label.');
  }
  return parsed;
}
