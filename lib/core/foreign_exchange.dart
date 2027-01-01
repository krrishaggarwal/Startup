/// Local exchange-rate and conversion helpers for foreign-currency vouchers.
/// Rates are expressed as business base-currency units for one foreign unit.
String baseCurrencyCode(Map<String, dynamic> data) {
  final business = data['business'] as Map? ?? const {};
  final raw = '${business['currency'] ?? 'INR'}'.trim().toUpperCase();
  return normalizeCurrencyCode(raw);
}

String normalizeCurrencyCode(String value) {
  final code = value.trim().toUpperCase();
  if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) {
    throw const FormatException('Enter a valid three-letter currency code.');
  }
  return code;
}

double roundForeignAmount(double value, String currency) {
  if (!value.isFinite) {
    throw const FormatException('Currency amount must be a finite number.');
  }
  final decimals = _minorUnits[normalizeCurrencyCode(currency)] ?? 2;
  final factor = _powersOfTen[decimals]!;
  return (value * factor).roundToDouble() / factor;
}

double convertForeignToBase({
  required double amount,
  required double exchangeRate,
  required String baseCurrency,
}) {
  if (!amount.isFinite || !exchangeRate.isFinite || exchangeRate <= 0) {
    throw const FormatException(
      'Enter a valid amount and positive exchange rate.',
    );
  }
  final converted = amount * exchangeRate;
  if (!converted.isFinite) {
    throw const FormatException(
      'Converted amount exceeds the supported range.',
    );
  }
  return roundForeignAmount(converted, baseCurrency);
}

double convertBaseToForeign({
  required double amount,
  required double exchangeRate,
  required String currency,
}) {
  if (!amount.isFinite || !exchangeRate.isFinite || exchangeRate <= 0) {
    throw const FormatException(
      'Enter a valid amount and positive exchange rate.',
    );
  }
  return roundForeignAmount(amount / exchangeRate, currency);
}

double baseInvoiceOutstanding(Map invoice) {
  final value =
      _number(invoice['amount']) -
      _number(invoice['returnedAmount']) -
      _number(invoice['paid']) +
      _number(invoice['fxUnrealizedAdjustment']);
  return _roundBase(value).clamp(0, double.infinity).toDouble();
}

double foreignInvoiceOutstanding({
  required Map invoice,
  required String baseCurrency,
}) {
  final currency = '${invoice['currency'] ?? baseCurrency}'.toUpperCase();
  if (currency == baseCurrency.toUpperCase()) {
    return baseInvoiceOutstanding(invoice);
  }
  if (invoice['foreignAmount'] == null) return 0;
  return roundForeignAmount(
    _number(invoice['foreignAmount']) -
        _number(invoice['foreignReturnedAmount']) -
        _number(invoice['foreignPaid']),
    currency,
  ).clamp(0, double.infinity).toDouble();
}

List<Map<String, dynamic>> exchangeRatesFor(Map<String, dynamic> data) =>
    ((data['settings'] as Map?)?['exchangeRates'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();

List<String> configuredCurrencyCodes(Map<String, dynamic> data) {
  final codes = <String>{baseCurrencyCode(data)};
  for (final row in exchangeRatesFor(data)) {
    final raw = '${row['currency'] ?? ''}'.trim();
    if (RegExp(r'^[A-Za-z]{3}$').hasMatch(raw)) {
      final code = raw.toUpperCase();
      if (code != baseCurrencyCode(data)) codes.add(code);
    }
  }
  return codes.toList()..sort();
}

/// Finds the latest saved rate effective on or before [date]. A missing rate
/// is an explicit error so vouchers cannot silently use a stale/default rate.
double exchangeRateForDate({
  required Map<String, dynamic> data,
  required String currency,
  required DateTime date,
}) {
  final code = normalizeCurrencyCode(currency);
  final baseCode = baseCurrencyCode(data);
  if (code == baseCode) return 1;
  final day = DateTime(date.year, date.month, date.day);
  final candidates =
      exchangeRatesFor(data).where((row) {
        if ('${row['currency']}'.toUpperCase() != code) return false;
        final effective = DateTime.tryParse('${row['effectiveDate'] ?? ''}');
        final rate = _number(row['rate']);
        return effective != null &&
            DateTime(
                  effective.year,
                  effective.month,
                  effective.day,
                ).compareTo(day) <=
                0 &&
            rate.isFinite &&
            rate > 0;
      }).toList()..sort(
        (a, b) => '${a['effectiveDate']}'.compareTo('${b['effectiveDate']}'),
      );
  if (candidates.isEmpty) {
    throw FormatException('No $code exchange rate is saved for ${_date(day)}.');
  }
  return _number(candidates.last['rate']);
}

/// Adds or replaces one currency's rate for an effective date. Prior rates
/// remain available so old vouchers are not repriced when settings change.
List<Map<String, dynamic>> saveExchangeRate({
  required List<Map> existing,
  required String currency,
  required double rate,
  required DateTime effectiveDate,
  required DateTime recordedAt,
  required String actor,
  required String baseCurrency,
}) {
  final code = normalizeCurrencyCode(currency);
  final base = normalizeCurrencyCode(baseCurrency);
  if (code == base) {
    throw const FormatException(
      'The base currency always has an exchange rate of 1.',
    );
  }
  if (!rate.isFinite || rate <= 0 || rate > 1e12) {
    throw const FormatException(
      'Exchange rate must be greater than zero and within range.',
    );
  }
  final day = DateTime(
    effectiveDate.year,
    effectiveDate.month,
    effectiveDate.day,
  );
  final output = existing
      .whereType<Map>()
      .map((row) => Map<String, dynamic>.from(row))
      .where((row) {
        final existingDate = DateTime.tryParse('${row['effectiveDate'] ?? ''}');
        return '${row['currency']}'.toUpperCase() != code ||
            existingDate == null ||
            DateTime(existingDate.year, existingDate.month, existingDate.day) !=
                day;
      })
      .toList();
  output.add({
    'id': '$code-${_date(day)}',
    'currency': code,
    'rate': rate,
    'effectiveDate': _date(day),
    'recordedAt': recordedAt.toIso8601String(),
    'recordedBy': actor,
  });
  output.sort((a, b) {
    final currencyOrder = '${a['currency']}'.compareTo('${b['currency']}');
    return currencyOrder != 0
        ? currencyOrder
        : '${a['effectiveDate']}'.compareTo('${b['effectiveDate']}');
  });
  return output;
}

double _number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

double _roundBase(double value) => (value * 100).roundToDouble() / 100;

String _date(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

const _powersOfTen = <int, double>{0: 1, 2: 100, 3: 1000};

const _minorUnits = <String, int>{
  'BHD': 3,
  'IQD': 3,
  'JOD': 3,
  'KWD': 3,
  'LYD': 3,
  'OMR': 3,
  'TND': 3,
  'CLP': 0,
  'ISK': 0,
  'JPY': 0,
  'KRW': 0,
  'PYG': 0,
  'UGX': 0,
  'VND': 0,
  'XAF': 0,
  'XOF': 0,
};

/// Settlement history includes non-cash return credit journals. The projected
/// direction is used by invoice history consumers, with no payment persisted.
Iterable<Map> invoiceSettlementRecords(Map<String, dynamic> data) sync* {
  yield* (data['payments'] as List? ?? const []).whereType<Map>();
  for (final journal
      in (data['journals'] as List? ?? const []).whereType<Map>()) {
    if (journal['sourceType'] != 'returnCreditApplication') continue;
    if (journal['allocations'] is List) {
      yield {...journal, 'type': journal['settlementDirection']};
      continue;
    }
    // Older base-currency credit journals stored the invoice link and ledger
    // entries. Read those posted facts without rewriting the original record.
    for (final collection in ['sales', 'purchases']) {
      final invoice = (data[collection] as List? ?? const [])
          .whereType<Map>()
          .where((row) => row['id'] == journal['invoiceId'])
          .firstOrNull;
      if (invoice == null ||
          invoice['legacyImported'] == true ||
          normalizeCurrencyCode(
                '${invoice['currency'] ?? baseCurrencyCode(data)}',
              ) !=
              baseCurrencyCode(data)) {
        continue;
      }
      final customer = collection == 'sales';
      final amount = (journal['entries'] as List? ?? const [])
          .whereType<Map>()
          .where(
            (entry) =>
                entry['account'] ==
                (customer ? 'Accounts receivable' : 'Accounts payable'),
          )
          .fold<double>(
            0,
            (total, entry) =>
                total +
                (entry[customer ? 'credit' : 'debit'] as num? ?? 0).toDouble(),
          );
      if (!amount.isFinite || amount <= 0) continue;
      yield {
        ...journal,
        'contactId': invoice['contactId'],
        'type': customer ? 'Received' : 'Paid',
        'allocations': [
          {'documentId': invoice['id'], 'amount': amount},
        ],
      };
    }
  }
}
