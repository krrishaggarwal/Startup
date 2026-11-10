import 'dart:convert';

import 'package:startup_app/core/ai_analytics.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final now = DateTime(2026, 10, 24);
  final data = <String, dynamic>{
    'products': [
      {
        'id': 'p1',
        'name': 'Rice',
        'stock': 4,
        'minimum': 10,
        'supplierLeadTimeDays': 7,
        'cost': 40,
      },
    ],
    'contacts': [
      {'id': 'c1', 'name': 'Asha Traders', 'type': 'Customer', 'balance': 500},
    ],
    'sales': [
      {
        'id': 's-current',
        'contactId': 'c1',
        'date': '2026-10-05',
        'dueDate': '2026-10-15',
        'amount': 120,
        'items': [
          {
            'productId': 'p1',
            'product': 'Rice',
            'quantity': 2,
            'taxable': 100,
            'amount': 120,
            'unitCost': 40,
          },
        ],
      },
      {
        'id': 's-prior',
        'contactId': 'c1',
        'date': '2026-09-12',
        'amount': 100,
        'items': [
          {
            'productId': 'p1',
            'product': 'Rice',
            'quantity': 2,
            'taxable': 100,
            'amount': 100,
            'unitCost': 40,
          },
        ],
      },
    ],
    'purchases': <dynamic>[],
    'returns': <dynamic>[],
    'payments': <dynamic>[],
    'expenses': <dynamic>[],
    'journals': [
      {
        'date': '2026-10-05',
        'entries': [
          {'account': 'Sales', 'debit': 0, 'credit': 100},
          {'account': 'Cost of goods sold', 'debit': 80, 'credit': 0},
        ],
      },
      {
        'date': '2026-09-12',
        'entries': [
          {'account': 'Sales', 'debit': 0, 'credit': 100},
          {'account': 'Cost of goods sold', 'debit': 80, 'credit': 0},
        ],
      },
    ],
  };
  final before = jsonEncode(data);
  const ai = LocalAiAnalytics();
  final reorder = ai.answer(
    data: data,
    question: 'Which products should I reorder?',
    now: now,
  );
  check(
    reorder.contains('Rice') && reorder.contains('suggested order'),
    'Offline reorder analysis did not recommend the low-stock product.',
  );
  final followUp = ai.answer(
    data: data,
    question: 'Who should I follow up with today?',
    now: now,
  );
  check(
    followUp.contains('Asha Traders') && followUp.contains('overdue'),
    'Offline follow-up analysis missed the overdue customer.',
  );
  final profit = ai.answer(
    data: data,
    question: 'Why did my profit fall this month?',
    now: now,
  );
  check(
    profit.contains('Posted-journal profit'),
    'Offline profit analysis did not use posted journal activity.',
  );
  final summary = ai.summary(data, now: now);
  check(
    summary.contains('local estimates'),
    'Dashboard summary does not identify its local estimate basis.',
  );
  check(
    jsonEncode(data) == before,
    'Local AI analytics must never modify business records.',
  );
  print('Verified offline, read-only business question analysis.');
}
