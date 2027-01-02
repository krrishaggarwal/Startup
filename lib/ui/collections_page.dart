import 'package:flutter/material.dart';

import '../core/collections.dart';

class CollectionsPage extends StatefulWidget {
  const CollectionsPage({
    super.key,
    required this.data,
    required this.canRecordPromise,
    required this.onRecordPromise,
  });
  final Map<String, dynamic> data;
  final bool canRecordPromise;
  final ValueChanged<CollectionInvoiceRow> onRecordPromise;

  @override
  State<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends State<CollectionsPage> {
  DateTime asOf = DateTime.now();
  String query = '';
  String customerId = '';
  bool overdueOnly = false;

  @override
  Widget build(BuildContext context) {
    final report = customerCollectionReport(widget.data, asOf: asOf);
    final customerIds = {
      ...report.customerTotals.keys,
      ...report.unallocatedAdvances.keys,
    }.toList()..sort();
    final customers = (widget.data['contacts'] as List? ?? const [])
        .whereType<Map>()
        .where((row) => row['type'] == 'Customer')
        .toList();
    final filtered = report.rows
        .where(
          (row) =>
              (customerId.isEmpty || row.customerId == customerId) &&
              (!overdueOnly || row.daysOverdue > 0) &&
              '${row.customer} ${row.number}'.toLowerCase().contains(
                query.toLowerCase(),
              ),
        )
        .toList();
    String money(num value) => '₹${value.toStringAsFixed(2)}';
    final forecast = report.upcomingPromises.fold<double>(
      0,
      (sum, promise) => sum + promise.amountRemaining,
    );
    final missedIds = report.missedPromises
        .map((promise) => promise.id)
        .toSet();
    final upcomingIds = report.upcomingPromises
        .map((promise) => promise.id)
        .toSet();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Customer collections',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          const Text(
            'Invoice dues and payment promises from saved records. Advances stay separate from invoice balances.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final selected = await showDatePicker(
                    context: context,
                    initialDate: asOf,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                  );
                  if (selected != null) setState(() => asOf = selected);
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  'As of ${asOf.year}-${asOf.month.toString().padLeft(2, '0')}-${asOf.day.toString().padLeft(2, '0')}',
                ),
              ),
              Text('Open invoices: ${money(report.totalOutstanding)}'),
              Text('Upcoming promises: ${money(forecast)}'),
              Text('Missed promises: ${report.missedPromises.length}'),
            ],
          ),
          if (!report.historyComplete) ...[
            const SizedBox(height: 10),
            Card(
              color: Colors.amber.shade50,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Collection totals need review. ${report.warnings.join(' ')}',
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final bucket in const [
                'notDue',
                '1-30',
                '31-60',
                '61-90',
                '90+',
              ])
                Chip(
                  label: Text(
                    '${bucket == 'notDue' ? 'Not due' : '$bucket days'}: ${money(report.ageing[bucket] ?? 0)}',
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Customer balances',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (customerIds.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('No open customer invoices for this date.'),
            ),
          for (final id in customerIds)
            ListTile(
              dense: true,
              title: Text(
                '${customers.where((c) => c['id'] == id).firstOrNull?['name'] ?? id}',
              ),
              subtitle: Text(
                'Unapplied advances and return credits: ${money(report.unallocatedAdvances[id] ?? 0)}',
              ),
              trailing: Text(money(report.customerTotals[id] ?? 0)),
            ),
          const SizedBox(height: 18),
          Text('Invoices', style: Theme.of(context).textTheme.titleMedium),
          TextField(
            decoration: const InputDecoration(
              labelText: 'Search customer or invoice',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) => setState(() => query = value),
          ),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<String>(
                value: customerId,
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('All customers'),
                  ),
                  for (final customer in customers)
                    DropdownMenuItem(
                      value: '${customer['id']}',
                      child: Text('${customer['name']}'),
                    ),
                ],
                onChanged: (value) => setState(() => customerId = value ?? ''),
              ),
              FilterChip(
                label: const Text('Overdue only'),
                selected: overdueOnly,
                onSelected: (value) => setState(() => overdueOnly = value),
              ),
            ],
          ),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                report.rows.isEmpty
                    ? 'No collection invoices for this date.'
                    : 'No invoices match the current search or filters.',
              ),
            ),
          for (final row in filtered)
            Card(
              child: ListTile(
                title: Text('${row.customer} · ${row.number}'),
                subtitle: Text(
                  '${row.daysOverdue > 0 ? '${row.daysOverdue} days overdue' : 'Not overdue'} · ${row.priority} priority · Due ${row.dueDate.year}-${row.dueDate.month.toString().padLeft(2, '0')}-${row.dueDate.day.toString().padLeft(2, '0')}',
                ),
                trailing: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      row.outstanding == null
                          ? 'History needs review'
                          : money(row.outstanding!),
                    ),
                    if (widget.canRecordPromise &&
                        DateUtils.isSameDay(asOf, DateTime.now()) &&
                        row.outstanding != null)
                      TextButton(
                        onPressed: () => widget.onRecordPromise(row),
                        child: const Text('Record promise'),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 18),
          Text(
            'Saved payment promise history',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if ((widget.data['collectionPromises'] as List? ?? const []).isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('No payment promises recorded yet.'),
            ),
          for (final promise
              in (widget.data['collectionPromises'] as List? ?? const [])
                  .whereType<Map>())
            ListTile(
              dense: true,
              title: Text(
                '${promise['dueDate']} · ${money((promise['amount'] as num? ?? 0))}',
              ),
              subtitle: Text(
                'Invoice ${promise['invoiceId']} · ${promise['note'] ?? ''} · ${promise['supersededAt'] != null
                    ? 'Superseded'
                    : missedIds.contains('${promise['id']}')
                    ? 'Missed at due date'
                    : upcomingIds.contains('${promise['id']}')
                    ? 'Upcoming'
                    : 'Settled or outside as-of date'}',
              ),
            ),
        ],
      ),
    );
  }
}
