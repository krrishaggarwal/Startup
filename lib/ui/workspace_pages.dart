part of '../main.dart';

class Dashboard extends StatelessWidget {
  const Dashboard({
    super.key,
    required this.data,
    required this.onNavigate,
    required this.onQuick,
    required this.onReorder,
    required this.canCreateSale,
    required this.canCreatePurchase,
    required this.canAddProduct,
    required this.canAddContact,
    required this.canViewReports,
    required this.onAi,
  });
  final Map<String, dynamic> data;
  final ValueChanged<int> onNavigate;
  final ValueChanged<String> onQuick;
  final ValueChanged<Map> onReorder;
  final bool canCreateSale;
  final bool canCreatePurchase;
  final bool canAddProduct;
  final bool canAddContact;
  final bool canViewReports;
  final VoidCallback? onAi;
  @override
  Widget build(BuildContext context) {
    final sales = data['sales'] as List;
    final liveSales = sales
        .where((record) => record['legacyImported'] != true)
        .toList();
    final historySales = sales
        .where((record) => record['legacyImported'] == true)
        .toList();
    final historyPurchases = (data['purchases'] as List)
        .where((record) => record['legacyImported'] == true)
        .toList();
    final historyPayments = (data['payments'] as List? ?? const [])
        .where((record) => record['legacyImported'] == true)
        .toList();
    final historyJournals = (data['journals'] as List? ?? const [])
        .where((record) => record['legacyImported'] == true)
        .toList();
    final archivedVouchers = (data['legacyVoucherHistory'] as List? ?? const [])
        .where(
          (record) =>
              record['legacyImported'] == true &&
              record['historyKind'] != 'Journals',
        )
        .toList();
    final products = data['products'] as List;
    final contacts = data['contacts'] as List;
    final today = DateTime.now();
    final todaySales = sales
        .where((e) {
          if (e['legacyImported'] == true) return false;
          final d = DateTime.tryParse(e['date'] ?? '');
          return d != null &&
              d.year == today.year &&
              d.month == today.month &&
              d.day == today.day;
        })
        .fold<double>(0, (s, e) => s + (e['amount'] as num).toDouble());
    final todaySalesReturns = (data['returns'] as List? ?? const [])
        .where((r) {
          final date = DateTime.tryParse('${r['date']}');
          return r['kind'] == 'sale' &&
              date != null &&
              date.year == today.year &&
              date.month == today.month &&
              date.day == today.day;
        })
        .fold<double>(0, (sum, r) => sum + _number(r['amount']));
    final insights = businessInsights(data, now: today);
    final reorderById = {
      for (final suggestion in (insights['reorder'] as List).cast<Map>())
        '${suggestion['productId']}': suggestion,
    };
    final low = products
        .where((product) => reorderById.containsKey('${product['id']}'))
        .map((product) {
          final suggestion = reorderById['${product['id']}']!;
          return Map<String, dynamic>.from(product)
            ..['recommendedOrderQuantity'] = suggestion['recommended']
            ..['suggestedLeadTimeDays'] = suggestion['leadTimeDays'];
        })
        .toList();
    final todayStart = DateTime(today.year, today.month, today.day);
    final overdue =
        [
          ...[
            'sales',
            'purchases',
          ].expand((key) => (data[key] as List).cast<Map>()),
          ...(data['interestCharges'] as List? ?? const []).whereType<Map>(),
        ].where((invoice) {
          if (invoice['legacyImported'] == true) return false;
          final dueDate = DateTime.tryParse(
            '${invoice['dueDate'] ?? invoice['date']}',
          );
          final outstanding = baseInvoiceOutstanding(invoice);
          return outstanding > 0 &&
              dueDate != null &&
              DateTime(
                dueDate.year,
                dueDate.month,
                dueDate.day,
              ).isBefore(todayStart);
        }).length;
    final purchases = (data['purchases'] as List)
        .where((r) {
          if (r['legacyImported'] == true) return false;
          final date = DateTime.tryParse('${r['date']}');
          return date != null &&
              date.year == today.year &&
              date.month == today.month &&
              date.day == today.day;
        })
        .fold<double>(0, (s, e) => s + _number(e['amount']));
    final todayPurchaseReturns = (data['returns'] as List? ?? const [])
        .where((r) {
          final date = DateTime.tryParse('${r['date']}');
          return r['kind'] == 'purchase' &&
              date != null &&
              date.year == today.year &&
              date.month == today.month &&
              date.day == today.day;
        })
        .fold<double>(0, (sum, r) => sum + _number(r['amount']));
    final outstandingDocuments = <Map<String, dynamic>>[];
    for (final key in ['sales', 'purchases']) {
      for (final invoice in (data[key] as List).whereType<Map>()) {
        if (invoice['legacyImported'] == true || invoice['isReturn'] == true) {
          continue;
        }
        final open = baseInvoiceOutstanding(invoice);
        if (!open.isFinite || open <= 0) continue;
        final dueDate = DateTime.tryParse(
          '${invoice['dueDate'] ?? invoice['date'] ?? ''}',
        );
        if (dueDate == null) continue;
        final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
        final overdueDays = todayStart.difference(dueDay).inDays;
        outstandingDocuments.add({
          ...Map<String, dynamic>.from(invoice),
          'kind': key == 'sales' ? 'Customer' : 'Supplier',
          'openAmount': open,
          'openForeignAmount': foreignInvoiceOutstanding(
            invoice: invoice,
            baseCurrency:
                '${(data['business'] as Map?)?['currency'] ?? 'INR'}',
          ),
          'overdueDays': overdueDays > 0 ? overdueDays : 0,
        });
      }
    }
    for (final charge
        in (data['interestCharges'] as List? ?? const []).whereType<Map>()) {
      final open = _number(charge['amount']) - _number(charge['paid']);
      if (open <= 0) continue;
      final dueDate = DateTime.tryParse(
        '${charge['dueDate'] ?? charge['date']}',
      );
      if (dueDate == null) continue;
      final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
      final overdueDays = todayStart.difference(dueDay).inDays;
      outstandingDocuments.add({
        ...Map<String, dynamic>.from(charge),
        'kind': charge['contactType'],
        'openAmount': open,
        'overdueDays': overdueDays > 0 ? overdueDays : 0,
      });
    }
    outstandingDocuments.sort((a, b) {
      final overdueOrder = _number(b['overdueDays'])
          .compareTo(_number(a['overdueDays']));
      if (overdueOrder != 0) return overdueOrder;
      final aDueDate = DateTime.tryParse('${a['dueDate'] ?? a['date'] ?? ''}');
      final bDueDate = DateTime.tryParse('${b['dueDate'] ?? b['date'] ?? ''}');
      if (aDueDate != null && bDueDate != null) {
        final dueDateOrder = aDueDate.compareTo(bDueDate);
        if (dueDateOrder != 0) return dueDateOrder;
      }
      return _number(b['openAmount']).compareTo(_number(a['openAmount']));
    });
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'A clear view of today',
            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.bold,
              color: ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(dateFormatShort(today), style: const TextStyle(color: muted)),
          const SizedBox(height: 23),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              if (canViewReports)
                _Metric(
                  label: 'Sales today',
                  value: _money(todaySales - todaySalesReturns),
                  icon: Icons.trending_up,
                  tint: const Color(0xFFE6F2EC),
                ),
              if (canViewReports)
                _Metric(
                  label: 'Customer dues',
                  value: _money(customerReceivables(contacts)),
                  icon: Icons.schedule_outlined,
                  tint: const Color(0xFFFFF2DC),
                ),
              if (canViewReports)
                _Metric(
                  label: 'Supplier payables',
                  value: _money(supplierPayables(contacts)),
                  icon: Icons.outbound_outlined,
                  tint: const Color(0xFFEAF0FA),
                ),
              _Metric(
                label: 'Products to restock',
                value: '${low.length}',
                icon: Icons.inventory_2_outlined,
                tint: const Color(0xFFFCEAE3),
              ),
              if (canViewReports)
                _Metric(
                  label: 'Overdue invoices',
                  value: '$overdue',
                  icon: Icons.event_busy_outlined,
                  tint: const Color(0xFFEAF0FA),
                ),
              if (canViewReports)
                _Metric(
                  label: 'Purchases today',
                  value: _money(purchases - todayPurchaseReturns),
                  icon: Icons.shopping_bag_outlined,
                  tint: const Color(0xFFEAF0FA),
                ),
            ],
          ),
          const SizedBox(height: 25),
          LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth > 760;
              return Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExpandedIf(
                    wide: wide,
                    child: _Panel(
                      title: 'Quick actions',
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          if (canCreateSale)
                            QuickAction(
                              label: 'New sale',
                              icon: Icons.add_shopping_cart,
                              onTap: () => onQuick('sale'),
                            ),
                          if (canAddProduct)
                            QuickAction(
                              label: 'Add product',
                              icon: Icons.inventory_2_outlined,
                              onTap: () => onQuick('product'),
                            ),
                          if (canAddContact)
                            QuickAction(
                              label: 'Add customer',
                              icon: Icons.person_add_alt,
                              onTap: () => onQuick('contact'),
                            ),
                          if (canCreatePurchase)
                            QuickAction(
                              label: 'Record purchase',
                              icon: Icons.shopping_bag_outlined,
                              onTap: () => onQuick('purchase'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (wide) const SizedBox(width: 14, height: 14),
                  ExpandedIf(
                    wide: wide,
                    child: _Panel(
                      title: 'Needs a look',
                      trailing: TextButton(
                        onPressed: () => onNavigate(3),
                        child: const Text('View stock'),
                      ),
                      child: low.isEmpty
                          ? const _Empty(
                              message: 'Everything is comfortably stocked.',
                            )
                          : Column(
                              children: low
                                  .take(4)
                                  .map(
                                    (p) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: const CircleAvatar(
                                        backgroundColor: Color(0xFFFCEAE3),
                                        child: Icon(
                                          Icons.priority_high,
                                          color: Color(0xFFB75B38),
                                        ),
                                      ),
                                      title: Text(p['name']),
                                      subtitle: Text(
                                        'Only ${p['stock']} ${p['unit']} left · suggest ${p['recommendedOrderQuantity']} · ${p['suggestedLeadTimeDays']}-day lead',
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            'Min ${p['minimum']}',
                                            style: const TextStyle(
                                              color: muted,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Ask supplier to reorder',
                                            onPressed: () =>
                                                onReorder(Map.from(p)),
                                            icon: const Icon(
                                              Icons.chat_outlined,
                                              color: green,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          if (canViewReports) ...[
            _Panel(
              title: 'Recent sales',
              trailing: TextButton(
                onPressed: () => onNavigate(1),
                child: const Text('All sales'),
              ),
              child: liveSales.isEmpty
                  ? const _Empty(message: 'Your saved sales will show up here.')
                  : Column(
                      children: liveSales
                          .take(5)
                          .map(
                            (r) => _RecordRow(
                              title: r['contact'],
                              subtitle: '${r['number']} · ${_date(r['date'])}',
                              amount: _money((r['amount'] as num).toDouble()),
                              status: r['status'],
                            ),
                          )
                          .toList(),
                    ),
            ),
            const SizedBox(height: 14),
            _Panel(
              title: 'Dues needing follow-up',
              trailing: TextButton(
                onPressed: () => onNavigate(5),
                child: const Text('All payments'),
              ),
              child: outstandingDocuments.isEmpty
                  ? const _Empty(message: 'No open invoices need attention.')
                  : Column(
                      children: outstandingDocuments.take(6).map((invoice) {
                        final late = _number(invoice['overdueDays']).toInt();
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: late > 0
                                ? const Color(0xFFFFF2DC)
                                : const Color(0xFFEAF0FA),
                            child: Icon(
                              late > 0
                                  ? Icons.event_busy_outlined
                                  : Icons.schedule_outlined,
                              color: late > 0 ? const Color(0xFFB36B22) : green,
                            ),
                          ),
                          title: Text(
                            '${invoice['contact']} · ${invoice['kind']}',
                          ),
                          subtitle: Text(
                            '${invoice['number']} · ${late > 0 ? '$late days overdue' : 'Due ${_date('${invoice['dueDate'] ?? invoice['date']}')}'}',
                          ),
                          trailing: Text(
                            _money(_number(invoice['openAmount'])),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          onTap: () => onNavigate(5),
                        );
                      }).toList(),
                    ),
            ),
            const SizedBox(height: 14),
            _Panel(
              title: 'Imported transaction history',
              trailing: TextButton(
                onPressed: () => onNavigate(7),
                child: const Text('Open reports'),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Historical records are for reference and are excluded from live balances and today’s figures.',
                    style: TextStyle(color: muted),
                  ),
                  const SizedBox(height: 8),
                  if (historySales.isEmpty &&
                      historyPurchases.isEmpty &&
                      historyPayments.isEmpty &&
                      historyJournals.isEmpty &&
                      archivedVouchers.isEmpty)
                    const _Empty(
                      message: 'No transaction history imported yet.',
                    )
                  else ...[
                    if (historySales.isNotEmpty)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${historySales.length} sales documents'),
                        subtitle: const Text('Imported sales history'),
                        trailing: Text(
                          _money(
                            historySales.fold<double>(
                              0,
                              (sum, record) => sum + _number(record['amount']),
                            ),
                          ),
                        ),
                      ),
                    if (historyPurchases.isNotEmpty)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${historyPurchases.length} purchase documents',
                        ),
                        subtitle: const Text('Imported purchase history'),
                        trailing: Text(
                          _money(
                            historyPurchases.fold<double>(
                              0,
                              (sum, record) => sum + _number(record['amount']),
                            ),
                          ),
                        ),
                      ),
                    if (historyPayments.isNotEmpty)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${historyPayments.length} receipts and payments',
                        ),
                        subtitle: const Text(
                          'Historical payments · not allocated',
                        ),
                        trailing: Text(
                          _money(
                            historyPayments.fold<double>(
                              0,
                              (sum, record) => sum + _number(record['amount']),
                            ),
                          ),
                        ),
                      ),
                    if (historyJournals.isNotEmpty ||
                        archivedVouchers.isNotEmpty)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${historyJournals.length + archivedVouchers.length} journals and archived vouchers',
                        ),
                        subtitle: const Text('Historical only · not posted'),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            _Panel(
              title: 'Local business intelligence',
              trailing: onAi == null
                  ? null
                  : TextButton.icon(
                      onPressed: onAi,
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text('Ask local AI'),
                    ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    LocalAiAnalytics().summary(
                      data,
                      currency: activeCurrency,
                      now: today,
                      insights: insights,
                    ),
                    style: const TextStyle(
                      color: ink,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (insights['marginAlert'] != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${insights['marginAlert']}',
                        style: const TextStyle(
                          color: Color(0xFFB75B38),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  for (final warning
                      in (insights['profitabilityWarnings'] as List? ??
                              const <dynamic>[])
                          .cast<String>())
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        warning,
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  if (insights['monthChangePercent'] != null)
                    Text(
                      'Sales to date this month are ${_number(insights['monthChangePercent']).abs().toStringAsFixed(1)}% ${_number(insights['monthChangePercent']) >= 0 ? 'above' : 'below'} the same dates last month.',
                      style: const TextStyle(color: ink),
                    ),
                  if ((insights['reorder'] as List).isNotEmpty)
                    Text(
                      'Restock soon: ${(insights['reorder'] as List).take(3).map((r) => '${r['product']} · order ${r['recommended']} (${r['leadTimeDays']}-day supplier lead)').join('; ')}.',
                    ),
                  if ((insights['topProducts'] as List).isNotEmpty)
                    Text(
                      'Top sellers: ${(insights['topProducts'] as List).take(3).map((p) => '${p['name']} · ${p['quantity']} sold').join('; ')}.',
                    ),
                  if ((insights['inactiveCustomers'] as List).isNotEmpty)
                    Text(
                      'Customers with no sale in 60+ days: ${(insights['inactiveCustomers'] as List).take(3).join(', ')}.',
                    ),
                  if ((insights['profitableProducts'] as List).isNotEmpty)
                    Text(
                      'Highest estimated gross profit product: ${(insights['profitableProducts'] as List).first['name']} · ${_money(_number((insights['profitableProducts'] as List).first['grossProfit']))}.',
                    ),
                  if ((insights['profitableCustomers'] as List).isNotEmpty)
                    Text(
                      'Highest estimated gross profit customer: ${(insights['profitableCustomers'] as List).first['name']} · ${_money(_number((insights['profitableCustomers'] as List).first['grossProfit']))}.',
                    ),
                  if (insights['monthChangePercent'] == null &&
                      (insights['reorder'] as List).isEmpty &&
                      (insights['inactiveCustomers'] as List).isEmpty)
                    const Text(
                      'More sales history will make trends and reorder suggestions more useful.',
                    ),
                  const SizedBox(height: 8),
                  Text(
                    'Cash received less payments and expenses: ${_money(_number(insights['cashNet']))}',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                  if (((insights['cashFlowForecast'] as Map)['forecast']
                          as List)
                      .isNotEmpty)
                    Builder(
                      builder: (context) {
                        final cashForecast =
                            insights['cashFlowForecast'] as Map;
                        final projection =
                            (cashForecast['forecast'] as List).last as Map;
                        return Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            'Cash forecast: ${_money(_number(cashForecast['averageMonthlyNet']))} historical net per month plus recorded open invoices by due date; projected cash at ${projection['month']}: ${_money(_number(projection['projectedEndingCash']))}. Due-date amounts are estimates.',
                            style: const TextStyle(color: muted, fontSize: 12),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ExpandedIf extends StatelessWidget {
  const ExpandedIf({super.key, required this.wide, required this.child});
  final bool wide;
  final Widget child;
  @override
  Widget build(BuildContext context) => wide
      ? Expanded(child: child)
      : SizedBox(width: double.infinity, child: child);
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    required this.icon,
    required this.tint,
  });
  final String label, value;
  final IconData icon;
  final Color tint;
  @override
  Widget build(BuildContext context) => Container(
    width: 225,
    padding: const EdgeInsets.all(19),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(17),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 17,
          backgroundColor: tint,
          child: Icon(icon, color: green, size: 18),
        ),
        const SizedBox(height: 17),
        Text(
          value,
          style: const TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(color: muted, fontSize: 13)),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.fromLTRB(19, 16, 19, 18),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(17),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

class QuickAction extends StatelessWidget {
  const QuickAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(label),
    style: OutlinedButton.styleFrom(
      foregroundColor: green,
      side: const BorderSide(color: line),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(message, style: const TextStyle(color: muted)),
  );
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.status,
  });
  final String title, subtitle, amount, status;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.w600, color: ink),
    ),
    subtitle: Text(subtitle),
    trailing: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(amount, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(
          status,
          style: TextStyle(
            fontSize: 12,
            color: status == 'Paid' ? green : const Color(0xFFB36B22),
          ),
        ),
      ],
    ),
  );
}

class RecordsPage extends StatefulWidget {
  const RecordsPage({
    super.key,
    required this.title,
    required this.kind,
    required this.records,
    required this.onAdd,
    required this.onReturn,
    required this.onOpen,
    required this.onOpenReturn,
  });
  final String title, kind;
  final List<Map<String, dynamic>> records;
  final VoidCallback onAdd;
  final VoidCallback onReturn;
  final ValueChanged<Map> onOpen;
  final ValueChanged<Map> onOpenReturn;
  @override
  State<RecordsPage> createState() => _RecordsPageState();
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({
    super.key,
    required this.orders,
    required this.canCreateSale,
    required this.canCreatePurchase,
    required this.onCreateSale,
    required this.onCreatePurchase,
    required this.onFulfill,
    required this.onCancel,
    required this.onOpen,
  });

  final List<Map<String, dynamic>> orders;
  final bool canCreateSale;
  final bool canCreatePurchase;
  final VoidCallback onCreateSale;
  final VoidCallback onCreatePurchase;
  final ValueChanged<Map> onFulfill;
  final ValueChanged<Map> onCancel;
  final ValueChanged<Map> onOpen;

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  String query = '';

  String get _emptyOrdersMessage =>
      switch ((widget.canCreateSale, widget.canCreatePurchase)) {
        (true, true) =>
          'No orders yet. Create a sales or purchase order to track pending quantities.',
        (true, false) =>
          'No orders yet. Create a sales order to track pending quantities.',
        (false, true) =>
          'No orders yet. Create a purchase order to track pending quantities.',
        (false, false) => 'No orders yet.',
      };

  @override
  Widget build(BuildContext context) {
    final orders = widget.orders.where((order) {
      final items = (order['items'] as List? ?? const []).whereType<Map>();
      final productText = items
          .map((line) => '${line['product'] ?? ''} ${line['sku'] ?? ''}')
          .join(' ');
      final text =
          '${order['number']} ${order['contact']} ${order['kind']} ${order['status']} $productText'
              .toLowerCase();
      return text.contains(query.toLowerCase());
    }).toList();

    return _PageFrame(
      title: 'Sales & purchase orders',
      subtitle: 'Track open commitments and fulfill them into posted invoices or purchases.',
      action: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (widget.canCreateSale)
            FilledButton.icon(
              onPressed: widget.onCreateSale,
              icon: const Icon(Icons.outbound_outlined),
              label: const Text('Sales order'),
            ),
          if (widget.canCreatePurchase)
            OutlinedButton.icon(
              onPressed: widget.onCreatePurchase,
              icon: const Icon(Icons.add_shopping_cart_outlined),
              label: const Text('Purchase order'),
            ),
        ],
      ),
      child: Column(
        children: [
          TextField(
            onChanged: (value) => setState(() => query = value),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'Search order, customer, supplier, or product',
            ),
          ),
          const SizedBox(height: 14),
          if (orders.isEmpty)
            _Empty(
              message: widget.orders.isEmpty
                  ? _emptyOrdersMessage
                  : 'No orders match that search.',
            )
          else
            for (final order in orders)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  onTap: () => widget.onOpen(order),
                  leading: CircleAvatar(
                    backgroundColor: order['kind'] == 'sale'
                        ? const Color(0xFFE6F2EC)
                        : const Color(0xFFEAF0FA),
                    child: Icon(
                      order['kind'] == 'sale'
                          ? Icons.outbound_outlined
                          : Icons.shopping_bag_outlined,
                      color: green,
                    ),
                  ),
                  title: Text(
                    '${order['number']} · ${order['contact']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${order['kind'] == 'sale' ? 'Sales order' : 'Purchase order'} · ${_date(order['date'])} · ${order['status']} · ${_money(_number(order['amount']))}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: false,
                  trailing:
                      order['status'] == 'Open' ||
                          order['status'] == 'Partially fulfilled'
                      ? Wrap(
                          spacing: 4,
                          children: [
                            IconButton(
                              tooltip: 'Fulfill remaining order quantities',
                              onPressed: () => widget.onFulfill(order),
                              icon: const Icon(Icons.fact_check_outlined),
                            ),
                            IconButton(
                              tooltip: 'Cancel remaining order',
                              onPressed: () => widget.onCancel(order),
                              icon: const Icon(Icons.cancel_outlined),
                            ),
                          ],
                        )
                      : const Icon(Icons.check_circle_outline, color: green),
                ),
              ),
        ],
      ),
    );
  }
}

class _RecordsPageState extends State<RecordsPage> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final allRecords = widget.records;
    final records = allRecords.where((r) {
      final products = ((r['items'] as List?) ?? [r])
          .cast<Map>()
          .map((item) => '${item['product']}')
          .join(' ');
      final text =
          '${r['number']} ${r['sourceVoucherNumber']} ${r['originalNumber']} ${r['contact']} $products ${r['status']}'
              .toLowerCase();
      return text.contains(query.toLowerCase());
    }).toList();
    return _PageFrame(
      title: widget.title,
      subtitle:
          'Search saved ${widget.title.toLowerCase()} by document, person, or product.',
      action: Wrap(
        spacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: widget.onReturn,
            icon: const Icon(Icons.assignment_return_outlined),
            label: const Text('Return'),
          ),
          FilledButton.icon(
            onPressed: widget.onAdd,
            icon: const Icon(Icons.add),
            label: Text('New ${widget.kind == 'sales' ? 'sale' : 'purchase'}'),
          ),
        ],
      ),
      child: allRecords.isEmpty
          ? const _Empty(
              message: 'Nothing here yet. Use the button above to add your first record.',
            )
          : Column(
              children: [
                TextField(
                  onChanged: (value) => setState(() => query = value),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'Search invoice, person, product, or status',
                  ),
                ),
                const SizedBox(height: 14),
                records.isEmpty
                    ? const _Empty(message: 'No documents match that search.')
                    : _TableCard(
                        headers: const [
                          'Number',
                          'Person',
                          'Date',
                          'Amount',
                          'Status',
                        ],
                        rows: records
                            .map<List<String>>(
                              (e) => [
                                '${e['number']}',
                                '${e['contact']}',
                                _date(e['date']),
                                e['currency'] == null
                                    ? _money(_number(e['amount']))
                                    : '${e['currency']} ${_number(e['foreignAmount']).toStringAsFixed(2)} · ${_money(_number(e['amount']))}',
                                e['_historyEntryType'] == 'return'
                                    ? (widget.kind == 'sales'
                                          ? 'Credit note'
                                          : 'Debit note')
                                    : '${e['status']}',
                              ],
                            )
                            .toList(),
                        onTap: (index) {
                          final record = Map.from(records[index]);
                          if (record['_historyEntryType'] == 'return') {
                            widget.onOpenReturn(record);
                          } else {
                            widget.onOpen(record);
                          }
                        },
                      ),
              ],
            ),
    );
  }
}

class ProductsPage extends StatefulWidget {
  const ProductsPage({
    super.key,
    required this.products,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    required this.onStockHistory,
    required this.canEdit,
    required this.canDelete,
  });
  final List<Map<String, dynamic>> products;
  final VoidCallback onAdd;
  final ValueChanged<Map> onEdit, onDelete;
  final ValueChanged<Map?> onStockHistory;
  final bool canEdit;
  final bool canDelete;
  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final all = widget.products;
    final items = all
        .where(
          (p) => '${p['name']} ${p['sku']} ${p['category']}'
              .toLowerCase()
              .contains(query.toLowerCase()),
        )
        .toList();
    return _PageFrame(
      title: 'Products & stock',
      subtitle: 'Search products, adjust details, and review stock.',
      action: Wrap(
        spacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: () => widget.onStockHistory(null),
            icon: const Icon(Icons.history),
            label: const Text('Stock history'),
          ),
          if (widget.canEdit)
            FilledButton.icon(
              onPressed: widget.onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add product'),
            ),
        ],
      ),
      child: Column(
        children: [
          TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'Search by product, SKU, or category',
            ),
          ),
          const SizedBox(height: 14),
          items.isEmpty
              ? _Empty(
                  message: all.isEmpty
                      ? 'Add your products and opening stock to get started.'
                      : 'No products match that search.',
                )
              : _TableCard(
                  headers: const [
                    'Product',
                    'SKU',
                    'Category',
                    'In stock',
                    'Sell price',
                  ],
                  rows: items
                      .map<List<String>>(
                        (p) => [
                          p['name'],
                          p['sku'].toString().isEmpty ? '—' : p['sku'],
                          p['category'].toString().isEmpty
                              ? '—'
                              : p['category'],
                          '${p['stock']} ${p['unit']}',
                          _money((p['price'] as num).toDouble()),
                        ],
                      )
                      .toList(),
                  alertRows: items
                      .map<bool>(
                        (p) => (p['stock'] as num) <= (p['minimum'] as num),
                      )
                      .toList(),
                  onTap: widget.canEdit
                      ? (i) => widget.onEdit(Map.from(items[i]))
                      : null,
                  onDelete: widget.canDelete
                      ? (i) => widget.onDelete(Map.from(items[i]))
                      : null,
                ),
        ],
      ),
    );
  }
}

class PeoplePage extends StatefulWidget {
  const PeoplePage({
    super.key,
    required this.contacts,
    required this.nextActions,
    required this.onAdd,
    required this.onAddProspect,
    required this.onOpen,
    required this.onDelete,
    required this.canEdit,
    required this.showBalances,
    required this.canDelete,
  });
  final List<Map<String, dynamic>> contacts;
  final List<Map<String, dynamic>> nextActions;
  final VoidCallback onAdd;
  final VoidCallback onAddProspect;
  final ValueChanged<Map> onDelete;
  final ValueChanged<Map> onOpen;
  final bool canEdit, showBalances, canDelete;
  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  String query = '';
  String typeFilter = 'All';
  @override
  Widget build(BuildContext context) {
    final all = widget.contacts;
    final people = all
        .where(
          (p) => (typeFilter == 'All' || p['type'] == typeFilter) &&
              '${p['name'] ?? ''} ${p['phone'] ?? ''} ${p['gstin'] ?? ''} ${p['type'] ?? ''} ${p['leadStatus'] ?? ''} ${p['lostReason'] ?? ''}'
              .toLowerCase()
              .contains(query.toLowerCase()),
        )
        .toList();
    return _PageFrame(
      title: 'People & leads',
      subtitle: 'Manage contacts, leads, follow-ups, and history.',
      action: widget.canEdit ? Wrap(spacing: 8, children: [
        OutlinedButton.icon(onPressed: widget.onAddProspect,
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: const Text('Add prospect')),
        FilledButton.icon(onPressed: widget.onAdd,
            icon: const Icon(Icons.add), label: const Text('Add person')),
      ]) : const SizedBox.shrink(),
      child: Column(
        children: [
          TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'Search name, phone, GSTIN, or type',
            ),
          ),
          const SizedBox(height: 10),
          DropdownButton<String>(
            value: typeFilter,
            items: const ['All', 'Prospect', 'Customer', 'Supplier']
                .map((type) => DropdownMenuItem(value: type, child: Text(type)))
                .toList(),
            onChanged: (value) => setState(() => typeFilter = value ?? 'All'),
          ),
          if (widget.nextActions.isNotEmpty) ...[
            const SizedBox(height: 10),
            _Panel(title: 'Suggested next actions', child: Column(
              children: widget.nextActions.take(6).map((action) => TextButton(
                onPressed: () {
                  final matching = all.where((p) => '${p['id']}' == '${action['contactId']}').toList();
                  if (matching.isNotEmpty) widget.onOpen(Map.from(matching.first));
                },
                child: Align(alignment: Alignment.centerLeft, child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${action['name']} · ${action['reason']}'),
                    Text('${action['date']}'.isEmpty ? 'Based on local contact and sales history' : '${action['date']}'),
                  ],
                )),
              )).toList(),
            )),
          ],
          const SizedBox(height: 14),
          people.isEmpty
              ? _Empty(
                  message: all.isEmpty
                      ? 'Add your first customer, supplier, or prospect.'
                      : 'No people match that search.',
                )
              : _TableCard(
                  headers: [
                    'Name',
                    'Type',
                    'Lead / follow-up',
                    'Phone',
                    'GSTIN',
                    if (widget.showBalances) 'Balance',
                  ],
                  rows: people
                      .map<List<String>>(
                        (p) => [
                          p['name'],
                          p['type'],
                          p['type'] == 'Prospect'
                              ? '${p['leadStatus'] ?? 'New'} · ${'${p['followUpDate'] ?? ''}'.isEmpty ? 'No follow-up' : p['followUpDate']}'
                              : '${p['followUpDate'] ?? ''}'.isEmpty ? '—' : '${p['followUpDate']}',
                          '${p['phone'] ?? ''}'.isEmpty ? '—' : '${p['phone']}',
                          '${p['gstin'] ?? ''}'.isEmpty ? '—' : '${p['gstin']}',
                          if (widget.showBalances)
                            _money((p['balance'] as num).toDouble()),
                        ],
                      )
                      .toList(),
                  onTap: (i) => widget.onOpen(Map.from(people[i])),
                  onDelete: widget.canDelete
                      ? (i) => widget.onDelete(Map.from(people[i]))
                      : null,
                ),
        ],
      ),
    );
  }
}

class PaymentsPage extends StatelessWidget {
  const PaymentsPage({
    super.key,
    required this.data,
    required this.onAdd,
    required this.onAllocate,
    required this.canAllocate,
    this.onReturnCredit,
      required this.canPrintCheques,
      required this.onPrintCheque,
  });
  final Map<String, dynamic> data;
  final VoidCallback onAdd;
  final ValueChanged<Map> onAllocate;
  final VoidCallback? onReturnCredit;
  final bool canAllocate;
  final bool canPrintCheques;
  final ValueChanged<Map> onPrintCheque;
  @override
  Widget build(BuildContext context) {
    final payments = data['payments'] as List;
    final advances = payments
        .whereType<Map>()
        .where(
          (payment) =>
              payment['legacyImported'] != true &&
              _number(payment['unallocated']) > 0,
        )
        .toList();
    final cheques = payments
        .whereType<Map>()
        .where((payment) => payment['paymentMode'] == 'Cheque')
        .toList();
    final now = DateTime.now();
    final dues = <Map<String, dynamic>>[];
    for (final key in ['sales', 'purchases']) {
      for (final invoice in (data[key] as List)) {
        if (invoice['legacyImported'] == true) continue;
        final outstanding = baseInvoiceOutstanding(invoice);
        if (outstanding <= 0) continue;
        final dueDate = DateTime.tryParse(
          '${invoice['dueDate'] ?? invoice['date']}',
        );
        dues.add({
          'contact': invoice['contact'],
          'number': invoice['number'],
          'direction': key == 'sales' ? 'Collect' : 'Pay',
          'due': outstanding,
          if (invoice['foreignAmount'] != null) ...{
            'currency': invoice['currency'],
            'foreignDue': (_number(invoice['foreignAmount']) -
                    _number(invoice['foreignReturnedAmount']) -
                    _number(invoice['foreignPaid']))
                .clamp(0, double.infinity)
                .toDouble(),
          },
          'daysLate': dueDate != null && dueDate.isBefore(now)
              ? now.difference(dueDate).inDays
              : 0,
        });
      }
    }
    for (final charge
        in (data['interestCharges'] as List? ?? const []).whereType<Map>()) {
      final outstanding = (_number(charge['amount']) - _number(charge['paid']))
          .clamp(0, double.infinity)
          .toDouble();
      if (outstanding <= 0) continue;
      final dueDate = DateTime.tryParse(
        '${charge['dueDate'] ?? charge['date']}',
      );
      dues.add({
        'contact': charge['contact'],
        'number': charge['number'],
        'direction': charge['contactType'] == 'Customer' ? 'Collect' : 'Pay',
        'due': outstanding,
        'daysLate': dueDate != null && dueDate.isBefore(now)
            ? now.difference(dueDate).inDays
            : 0,
      });
    }
    dues.sort(
      (a, b) => _number(b['daysLate']).compareTo(_number(a['daysLate'])),
    );
    return _PageFrame(
      title: 'Payments & dues',
      subtitle: 'Open invoice balances, sorted by how overdue they are.',
      action: Wrap(spacing: 8, children: [
        if (canAllocate && onReturnCredit != null)
          OutlinedButton(onPressed: onReturnCredit, child: const Text('Return credits')),
        FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add),
            label: const Text('Record payment')),
      ]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (advances.isNotEmpty) ...[
            _Panel(
              title: 'Unallocated advances',
              child: Column(
                children: advances.map((payment) {
                  final direction = '${payment['type']}';
                  return Card(
                    color: Colors.white,
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      side: const BorderSide(color: line),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      title: Text(
                        '${payment['contact']} · ${direction == 'Received' ? 'Customer advance' : 'Supplier advance'}',
                      ),
                      subtitle: Text(
                        '${_date(payment['date'])} · ${payment['note'] ?? 'Payment'}',
                      ),
                      trailing: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Text(
                            payment['currency'] == null
                                ? _money(_number(payment['unallocated']))
                                : '${payment['currency']} ${_number(payment['foreignUnallocated']).toStringAsFixed(2)} · ${_money(_number(payment['unallocated']))}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (canAllocate)
                            OutlinedButton(
                              onPressed: () => onAllocate(payment),
                              child: const Text('Apply to invoices'),
                            ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
          ],
          _Panel(
            title: 'Outstanding invoices',
            child: dues.isEmpty
                ? const _Empty(message: 'There are no unpaid invoices.')
                : _TableCard(
                    headers: const [
                      'Person',
                      'Invoice',
                      'Collect / pay',
                      'Open amount',
                      'Overdue',
                    ],
                    rows: dues
                        .map<List<String>>(
                          (d) => [
                            '${d['contact']}',
                            '${d['number']}',
                            '${d['direction']}',
                            d['currency'] == null
                                ? _money(_number(d['due']))
                                : '${d['currency']} ${_number(d['foreignDue']).toStringAsFixed(2)} · ${_money(_number(d['due']))}',
                            _number(d['daysLate']) == 0
                                ? 'Not overdue'
                                : '${d['daysLate']} days',
                          ],
                        )
                        .toList(),
                    alertRows: dues
                        .map((d) => _number(d['daysLate']) > 0)
                        .toList(),
                  ),
          ),
          const SizedBox(height: 16),
          _Panel(
            title: 'Cheque register',
            child: cheques.isEmpty
                ? const _Empty(message: 'Supplier cheques will appear here.')
                : Column(
                    children: cheques.map((payment) {
                      final chequeDate = DateTime.tryParse(
                        '${payment['chequeDate'] ?? ''}',
                      );
                      final dateLabel = chequeDate == null
                          ? 'Date unavailable'
                          : '${chequeDate.day.toString().padLeft(2, '0')}/'
                                '${chequeDate.month.toString().padLeft(2, '0')}/'
                                '${chequeDate.year}';
                      return Card(
                        color: Colors.white,
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          side: const BorderSide(color: line),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListTile(
                          title: Text(
                            '${payment['chequePayee'] ?? payment['contact']} · Cheque ${payment['chequeNumber'] ?? '—'}',
                          ),
                          subtitle: Text(
                            '$dateLabel · ${payment['contact']} · ${payment['note'] ?? 'Supplier payment'}',
                          ),
                          trailing: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              Text(
                                _money(_number(payment['amount'])),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (canPrintCheques)
                                OutlinedButton.icon(
                                  onPressed: () => onPrintCheque(payment),
                                  icon: const Icon(Icons.print_outlined),
                                  label: const Text('Print / reprint'),
                                ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
          const SizedBox(height: 16),
          _Panel(
            title: 'Payment history',
            child: payments.isEmpty
                ? const _Empty(message: 'Payments you record will appear here.')
                : _TableCard(
                    headers: const [
                      'Person',
                      'Direction',
                      'Date',
                      'Amount',
                      'Applied to',
                      'Note',
                    ],
                    rows: payments.map<List<String>>((p) {
                      final allocations = (p['allocations'] as List? ?? const [])
                          .whereType<Map>()
                          .map(
                            (item) =>
                                    '${item['number'] ?? item['documentId']} (${item['currency'] == null ? '' : '${item['currency']} ${_number(item['foreignAmount']).toStringAsFixed(2)} · '}${_money(_number(item['amount']))})',
                          )
                          .toList();
                      final sourceAllocations =
                          (p['sourceAllocations'] as List? ?? const [])
                              .whereType<Map>()
                              .where(
                                (item) =>
                                    item['status'] ==
                                    'Linked by Tally bill reference',
                              )
                              .map(
                                (item) =>
                                    '${item['documentNumber'] ?? item['reference']} (${_money(_number(item['amount']))})',
                              )
                              .toList();
                      final appliedTo = allocations.isNotEmpty
                          ? allocations.join(', ')
                          : p['legacyImported'] == true
                          ? [
                              if (sourceAllocations.isNotEmpty)
                                'Tally source: ${sourceAllocations.join(', ')}',
                              if (_number(p['sourceUnallocated']) > 0)
                                'Source unallocated ${_money(_number(p['sourceUnallocated']))}',
                              if ('${p['sourceAllocationStatus'] ?? ''}'
                                  .isNotEmpty)
                                '${p['sourceAllocationStatus']}',
                              'Live balances unchanged',
                            ].join(' · ')
                          : _number(p['unallocated']) > 0
                          ? 'Unallocated ${_money(_number(p['unallocated']))}'
                          : '—';
                      return [
                        p['contact'],
                        p['type'],
                        _date(p['date']),
                        p['currency'] == null
                            ? _money(_number(p['amount']))
                            : '${p['currency']} ${_number(p['foreignAmount']).toStringAsFixed(2)} · ${_money(_number(p['amount']))}',
                        appliedTo,
                        p['note'].toString().isEmpty ? '—' : p['note'],
                      ];
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

class ExpensesPage extends StatelessWidget {
  const ExpensesPage({super.key, required this.data, required this.onAdd});
  final Map<String, dynamic> data;
  final VoidCallback onAdd;
  @override
  Widget build(BuildContext context) {
    final rows = data['expenses'] as List;
    return _PageFrame(
      title: 'Expenses',
      subtitle: 'Track everyday business spending.',
      action: FilledButton.icon(
        onPressed: onAdd,
        icon: const Icon(Icons.add),
        label: const Text('Add expense'),
      ),
      child: rows.isEmpty
          ? const _Empty(
              message:
                  'Record rent, transport, salaries, and other expenses here.',
            )
          : _TableCard(
              headers: const ['Category', 'Note', 'Date', 'Amount'],
              rows: rows
                  .map<List<String>>(
                    (p) => [
                      p['category'],
                      p['note'],
                      _date(p['date']),
                      _money((p['amount'] as num).toDouble()),
                    ],
                  )
                  .toList(),
            ),
    );
  }
}

class ReportsPage extends StatelessWidget {
  const ReportsPage({
    super.key,
    required this.data,
    required this.canPostJournal,
    required this.canPostInterest,
    required this.onAddLedgerInterestRule,
    required this.onEditLedgerInterestRule,
    required this.onPostLedgerInterest,
    required this.canExport,
    required this.canImport,
    required this.onAddJournal,
    required this.onPostInterest,
    required this.onExport,
    required this.onImportGstr2b,
    required this.canManageEcoSupplies,
    required this.onAddEcoSupply,
    required this.onEditEcoSupply,
    required this.onDeleteEcoSupply,
  });
  final Map<String, dynamic> data;
  final bool canPostJournal;
  final bool canPostInterest;
  final VoidCallback onAddLedgerInterestRule;
  final bool canExport;
  final bool canImport;
  final bool canManageEcoSupplies;
  final VoidCallback onAddJournal, onExport, onImportGstr2b;
  final ValueChanged<Map> onPostInterest;
  final ValueChanged<Map> onEditLedgerInterestRule, onPostLedgerInterest;
  final VoidCallback onAddEcoSupply;
  final ValueChanged<Map> onEditEcoSupply, onDeleteEcoSupply;
  @override
  Widget build(BuildContext context) {
    final sales = data['sales'] as List;
    final purchases = data['purchases'] as List;
    final expenses = data['expenses'] as List;
    final liveSales = sales
        .where((record) => record['legacyImported'] != true)
        .toList();
    final livePurchases = purchases
        .where((record) => record['legacyImported'] != true)
        .toList();
    final importedSales = sales
        .where((record) => record['legacyImported'] == true)
        .toList();
    final importedPurchases = purchases
        .where((record) => record['legacyImported'] == true)
        .toList();
    final importedHistory = [
      ...importedSales,
      ...importedPurchases,
      ...(data['payments'] as List? ?? const []).where(
        (record) => record['legacyImported'] == true,
      ),
      ...(data['journals'] as List? ?? const []).where(
        (record) => record['legacyImported'] == true,
      ),
      ...(data['legacyVoucherHistory'] as List? ?? const []).where(
        (record) => record['legacyImported'] == true,
      ),
    ];
    final importedHistoryIds = <String>{};
    final importedHistoryCount = importedHistory.where((record) {
      final number =
          '${record['sourceVoucherNumber'] ?? record['number'] ?? ''}';
      final date = '${record['date'] ?? ''}'.split('T').first;
      final identity =
          '${record['legacySource'] ?? ''}|${record['sourceVoucherType'] ?? record['historyKind'] ?? ''}|${number.toLowerCase()}|$date';
      return number.isEmpty || importedHistoryIds.add(identity);
    }).length;
    final totalSales = liveSales.fold<double>(
      0,
      (s, x) => s + _number(x['amount']) - _number(x['returnedAmount']),
    );
    final totalPurchases = livePurchases.fold<double>(
      0,
      (s, x) => s + _number(x['amount']) - _number(x['returnedAmount']),
    );
    final recordedExpenses = expenses.fold<double>(
      0,
      (s, x) => s + (x['amount'] as num).toDouble(),
    );
    final products = data['products'] as List;
    final stockValue = products.fold<double>(
      0,
      (s, p) =>
          s + (p['stock'] as num).toDouble() * (p['cost'] as num).toDouble(),
    );
    final contacts = data['contacts'] as List;
    final insights = businessInsights(data);
    final gstr2bMatches = buildGstr2bReconciliationReport(data);
    final gstr2bCounts = <String, int>{};
    for (final row in gstr2bMatches.skip(1)) {
      gstr2bCounts[row[0]] = (gstr2bCounts[row[0]] ?? 0) + 1;
    }
    final accountBalances = <String, double>{};
    final unbalancedJournals = <Map>[];
    for (final journal in (data['journals'] as List? ?? const [])) {
      if (journal['legacyImported'] == true) continue;
      var debits = 0.0;
      var credits = 0.0;
      for (final entry in (journal['entries'] as List? ?? const [])) {
        final account = '${entry['account']}';
        final debit = _number(entry['debit']);
        final credit = _number(entry['credit']);
        debits += debit;
        credits += credit;
        accountBalances[account] =
            (accountBalances[account] ?? 0) + debit - credit;
      }
      if ((debits - credits).abs() > 0.01) unbalancedJournals.add(journal);
    }
    final receivable = customerReceivables(contacts);
    final customerAdvanceTotal = customerAdvances(contacts);
    final payable = supplierPayables(contacts);
    final supplierAdvanceTotal = supplierAdvances(contacts);
    final summary = Wrap(
      spacing: 14,
      runSpacing: 14,
      children: [
        _ReportTile(
          'Sales recorded',
          _money(totalSales),
          '${liveSales.length} invoices · excludes imported history',
        ),
        _ReportTile(
          'Purchases recorded',
          _money(totalPurchases),
          '${livePurchases.length} records · excludes imported history',
        ),
        _ReportTile(
          'Imported transaction history',
          '$importedHistoryCount records',
          'Reference history only · not posted to balances or accounting',
        ),
        _ReportTile(
          'Expenses',
          _money(recordedExpenses),
          '${expenses.length} entries',
        ),
        _ReportTile(
          'Recorded sales less spend',
          _money(totalSales - totalPurchases - recordedExpenses),
          'Simple estimate; not a statutory profit figure',
        ),
        _ReportTile(
          'Customer balances',
          _money(receivable),
          'Outstanding amounts',
        ),
        _ReportTile('Supplier balances', _money(payable), 'Amounts owed'),
        _ReportTile(
          'Customer advances',
          _money(customerAdvanceTotal),
          'Customer credits held',
        ),
        _ReportTile(
          'Supplier advances',
          _money(supplierAdvanceTotal),
          'Paid ahead to suppliers',
        ),
        _ReportTile(
          'Stock at purchase cost',
          _money(stockValue),
          '${products.length} products',
        ),
        _ReportTile(
          'Cash movement estimate',
          _money(_number(insights['cashNet'])),
          'Receipts less payments and expenses',
        ),
        _ReportTile(
          'Sales change this month',
          insights['monthChangePercent'] == null
              ? '—'
              : '${_number(insights['monthChangePercent']).toStringAsFixed(1)}%',
          'Compared with last month',
        ),
        _ReportTile(
          'Customers to follow up',
          '${(insights['inactiveCustomers'] as List).length}',
          'No recorded sale in 60 days',
        ),
        _ReportTile(
          'Unbalanced journals',
          '${unbalancedJournals.length}',
          unbalancedJournals.isEmpty
              ? 'Debits and credits match'
              : 'Review the journal entries below',
        ),
      ],
    );
    final accounts = accountBalances.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    double account(String name) => accountBalances[name] ?? 0;
    final reportThrough = DateTime.now();
    final interestRows = interestCalculationRows(data, asOf: reportThrough);
    final ledgerInterest = ledgerInterestRows(data, asOf: reportThrough);
    final ledgerInterestRules =
        ((data['settings'] as Map?)?['interestLedgerRules'] as List? ??
                const [])
            .whereType<Map>()
            .toList();
    final integrity = accountingIntegrityReport(data, through: reportThrough);
    final integrityWarnings = (integrity['warnings'] as List)
        .whereType<Map>()
        .toList();
    final integrityTrial = integrity['trialBalance'] as Map;
    final integrityBalance = integrity['balanceSheet'] as Map;
    final integrityPostings = integrity['transactionPostingChecks'] as Map;
    final accountingYearFrom = accountingYearStart(
      data['business'] as Map?,
      date: reportThrough,
    );
    final accountingYear = accountingYearLabel(
      data['business'] as Map?,
      date: reportThrough,
    );
    final pnl = profitAndLoss(
      data,
      from: accountingYearFrom,
      through: reportThrough,
    );
    final costCentreReport = costCenterProfitAndLoss(
      data,
      from: accountingYearFrom,
      through: reportThrough,
    );
    final budgetReport = budgetVarianceReport(data, asOf: reportThrough);
    final activeScenarios = (data['scenarios'] as List? ?? const [])
        .whereType<Map>()
        .where((scenario) => scenario['active'] != false)
        .toList();
    final scenarioReports = activeScenarios.map((scenario) {
      return scenarioFinancialComparison(
        data,
        '${scenario['id']}',
        from: accountingYearFrom,
        through: reportThrough,
      );
    }).toList();
    final balance = balanceSheet(data, asOf: reportThrough);
    final cashReport = cashMovement(
      data,
      from: accountingYearFrom,
      through: reportThrough,
    );
    final revenue = _number(pnl['totalIncome']);
    final costOfGoods = account('Cost of goods sold');
    final totalExpenses = _number(pnl['totalExpenses']);
    final operatingExpenses = totalExpenses - costOfGoods;
    final netProfit = _number(pnl['netProfit']);
    final assets = _number(balance['totalAssets']);
    final liabilities = _number(balance['totalLiabilities']);
    final equity = _number(balance['totalEquity']);
    return _PageFrame(
      title: 'Business snapshot',
      subtitle: 'Totals from the records saved on this device.',
      action: canPostJournal || canExport || canImport
          ? Wrap(
              spacing: 8,
              children: [
                if (canPostJournal)
                  FilledButton.icon(
                    onPressed: onAddJournal,
                    icon: const Icon(Icons.post_add_outlined),
                    label: const Text('Manual journal'),
                  ),
                if (canExport)
                  OutlinedButton.icon(
                    onPressed: onExport,
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Export report'),
                  ),
                if (canImport)
                  OutlinedButton.icon(
                    onPressed: onImportGstr2b,
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('Match GST statement'),
                  ),
              ],
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          summary,
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: _Panel(
              title:
                  'Interest calculations · as of ${_date(reportThrough.toIso8601String())}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Bill-wise simple-interest calculation for Aangan invoices. Set terms in People → edit a customer or supplier. Select a row with unposted interest to record a separate charge and balanced journal. Imported reference history and opening balances are excluded because they lack dated settlement detail.',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                  if (interestRows.isEmpty)
                    const Text(
                      'No overdue interest is configured. Add a rate to a customer or supplier to calculate it.',
                    )
                  else
                    _TableCard(
                      headers: const [
                        'Contact',
                        'Invoice',
                        'Due date',
                        'Open principal',
                        'Rate',
                        'Days',
                        'History detail',
                        'Accrued',
                        'Charged',
                        'Unposted',
                      ],
                      rows: interestRows
                          .map<List<String>>(
                            (row) => [
                              '${row['contact']}',
                              '${row['number']}',
                              _date('${row['dueDate'] ?? ''}'),
                              _money(_number(row['principal'])),
                              '${_number(row['annualRate']).toStringAsFixed(2)}%',
                              '${row['days']}',
                              row['historyComplete'] == true
                                  ? 'Dated events'
                                  : 'Invoice-date fallback',
                              _money(_number(row['interest'])),
                              _money(_number(row['previouslyCharged'])),
                              _money(_number(row['unpostedInterest'])),
                            ],
                          )
                          .toList(),
                      onTap: canPostInterest
                          ? (index) {
                              final row = interestRows[index];
                              if (_number(row['unpostedInterest']) > 0) {
                                onPostInterest(row);
                              }
                            }
                          : null,
                    ),
                  if (canPostInterest &&
                      interestRows.any(
                        (row) => _number(row['unpostedInterest']) > 0,
                      ))
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Select an invoice row to record its unposted interest. Charges are posted without GST or TDS calculation; review the applicable tax treatment before recording.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  if (interestRows.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Calculated total: ${_money(totalCalculatedInterest(interestRows))}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: _Panel(
              title:
                  'Ledger-balance interest · as of ${_date(reportThrough.toIso8601String())}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Calculate interest on dated debit, credit, or either balances for Asset and Liability ledgers. Imported journals can be included per rule. Avoid duplicating bill-wise interest on Accounts receivable or payable.',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                      if (canPostInterest)
                        OutlinedButton.icon(
                          onPressed: onAddLedgerInterestRule,
                          icon: const Icon(Icons.add),
                          label: const Text('Add account rule'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (ledgerInterestRules.isEmpty)
                    const Text(
                      'No ledger-balance interest rules are configured.',
                    )
                  else
                    for (final rule in ledgerInterestRules)
                      for (final row in [
                        ledgerInterest
                            .where((item) => item['ruleId'] == rule['id'])
                            .firstOrNull,
                      ])
                        Card(
                          elevation: 0,
                          margin: const EdgeInsets.only(bottom: 8),
                          color: Colors.white,
                          child: ListTile(
                            title: Text('${rule['account']}'),
                            subtitle: Text(
                              row == null
                                  ? 'Disabled'
                                  : '${row['balanceType']} balance ${_money(_number(row['balance']))} · ${_number(row['annualRate']).toStringAsFixed(2)}% p.a. · ${row['days']} days · Interest ${_money(_number(row['interest']))} · ${row['historyComplete'] == true ? 'complete dated history' : 'imported history excluded'}',
                            ),
                            isThreeLine: true,
                            trailing: Wrap(
                              spacing: 4,
                              children: [
                                if (canPostInterest)
                                  IconButton(
                                    tooltip: 'Edit rule',
                                    onPressed: () =>
                                        onEditLedgerInterestRule(rule),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                if (canPostInterest &&
                                    row != null &&
                                    _number(row['unpostedInterest']) > 0)
                                  TextButton.icon(
                                    onPressed: () => onPostLedgerInterest(row),
                                    icon: const Icon(Icons.post_add_outlined),
                                    label: Text(
                                      'Post ${_money(_number(row['unpostedInterest']))}',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: _Panel(
              title:
                  'Accounting integrity · as of ${_date(reportThrough.toIso8601String())}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    integrityWarnings.isEmpty
                        ? 'No journal, transaction posting, or statement warnings were found in the saved data.'
                        : '${integrityWarnings.length} item${integrityWarnings.length == 1 ? '' : 's'} need review. These checks do not certify tax filings or statutory accounts.',
                    style: TextStyle(
                      color: integrityWarnings.isEmpty
                          ? green
                          : const Color(0xFFB75B38),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _TableCard(
                    headers: const ['Check', 'Status / amount'],
                    rows: [
                      [
                        'Trial balance difference',
                        _money(_number(integrityTrial['difference'])),
                      ],
                      [
                        'Balance sheet difference',
                        _money(_number(integrityBalance['difference'])),
                      ],
                      [
                        'Transaction journals checked',
                        '${integrityPostings['checked']}',
                      ],
                      [
                        'Payments needing journal review',
                        '${integrityPostings['unverifiedPayments']}',
                      ],
                      [
                        'Inventory costs needing review',
                        '${integrityPostings['unverifiedInventoryCosts']}',
                      ],
                      [
                        'Historical journals excluded from statements',
                        '${integrity['historicalJournalsExcluded']}',
                      ],
                    ],
                  ),
                  if (integrityWarnings.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final warning in integrityWarnings.take(8))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Text(
                          '• ${warning['reference'] ?? 'Journal'}: ${warning['reason'] ?? 'Review required'}${warning['date'] == null ? '' : ' · ${_date('${warning['date']}')}'}',
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                    if (integrityWarnings.length > 8)
                      Text(
                        'And ${integrityWarnings.length - 8} more. Export Accounting integrity checks for the full list.',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (canManageEcoSupplies ||
              (data['ecommerceOperatorSupplies'] as List? ?? const [])
                  .isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: _Panel(
                title: 'E-commerce operator supplies · GSTR-1 Table 15',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (canManageEcoSupplies)
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.icon(
                          onPressed: onAddEcoSupply,
                          icon: const Icon(Icons.add),
                          label: const Text('Add supply'),
                        ),
                      ),
                    const SizedBox(height: 8),
                    _TableCard(
                      headers: const [
                        'Date',
                        'Class',
                        'Business GSTIN',
                        'Supplier GSTIN',
                        'Recipient GSTIN',
                        'Description',
                        'Taxable',
                        'GST',
                      ],
                      rows:
                          (data['ecommerceOperatorSupplies'] as List? ??
                                  const [])
                              .whereType<Map>()
                              .map(
                                (supply) => [
                                  _date('${supply['supplyDate'] ?? ''}'),
                                  '${supply['section'] ?? ''}',
                                  '${supply['businessGstin'] ?? ''}',
                                  '${supply['supplierGstin'] ?? 'Unregistered'}',
                                  '${supply['recipientGstin'] ?? 'Unregistered'}',
                                  '${supply['description'] ?? ''}',
                                  _money(_number(supply['taxableValue'])),
                                  _money(
                                    _number(supply['igst']) +
                                        _number(supply['cgst']) +
                                        _number(supply['sgst']) +
                                        _number(supply['cess']),
                                  ),
                                ],
                              )
                              .toList(),
                      onTap: canManageEcoSupplies
                          ? (index) => onEditEcoSupply(
                              (data['ecommerceOperatorSupplies'] as List)
                                  .whereType<Map>()
                                  .elementAt(index),
                            )
                          : null,
                      onDelete: canManageEcoSupplies
                          ? (index) => onDeleteEcoSupply(
                              (data['ecommerceOperatorSupplies'] as List)
                                  .whereType<Map>()
                                  .elementAt(index),
                            )
                          : null,
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Review workpaper only. Confirm records and current GSTN requirements before filing.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if ((data['gst2bRecords'] as List? ?? const []).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: _Panel(
                title: 'Purchase matching · GSTR-2B',
                child: _TableCard(
                  headers: const ['Result', 'Documents'],
                  rows: gstr2bCounts.entries
                      .map((entry) => [entry.key, '${entry.value}'])
                      .toList(),
                ),
              ),
            ),
          if ((data['gst2bRecords'] as List? ?? const []).any(
            (row) => row is Map && row['statementType'] == 'GSTR-2A',
          ))
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: _Panel(
                title: 'Purchase matching · GSTR-2A',
                child: _TableCard(
                  headers: const ['Result', 'Documents'],
                  rows:
                      buildGstrPurchaseReconciliationReport(
                            data,
                            statementType: 'GSTR-2A',
                          )
                          .skip(1)
                          .fold<Map<String, int>>({}, (counts, row) {
                            counts[row[0]] = (counts[row[0]] ?? 0) + 1;
                            return counts;
                          })
                          .entries
                          .map((entry) => [entry.key, '${entry.value}'])
                          .toList(),
                ),
              ),
            ),
          if ((insights['topProducts'] as List).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: _Panel(
                title: 'Best-selling products',
                child: _TableCard(
                  headers: const ['Product', 'Quantity', 'Sales value'],
                  rows: (insights['topProducts'] as List)
                      .map<List<String>>(
                        (r) => [
                          '${r['name']}',
                          '${r['quantity']}',
                          _money(_number(r['revenue'])),
                        ],
                      )
                      .toList(),
                ),
              ),
            ),
          if (accounts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _Panel(
                title: 'Account activity · debit less credit',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Pre-upgrade records or missing opening adjustments can make balances incomplete.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                    _TableCard(
                      headers: const ['Account', 'Balance'],
                      rows: accounts
                          .map((e) => [e.key, _money(e.value)])
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
          if (accounts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _Panel(
                title: 'Working statements · FY $accountingYear',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'These are management estimates. Legacy records and unentered bank, tax, and equity activity can make them incomplete.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                    _TableCard(
                      headers: const ['Statement', 'Account', 'Amount'],
                      rows: [
                        [
                          'Profit & loss',
                          'Revenue less returns',
                          _money(revenue),
                        ],
                        [
                          'Profit & loss',
                          'Cost of goods sold',
                          _money(costOfGoods),
                        ],
                        [
                          'Profit & loss',
                          'Operating expenses',
                          _money(operatingExpenses),
                        ],
                        ...((pnl['income'] as Map<String, double>).entries).map(
                          (e) => [
                            'Income · ${e.key}',
                            'Income',
                            _money(e.value),
                          ],
                        ),
                        ...((pnl['expenses'] as Map<String, double>).entries)
                            .map(
                              (e) => [
                                'Expense · ${e.key}',
                                'Expense',
                                _money(e.value),
                              ],
                            ),
                        [
                          'Profit & loss',
                          'Estimated net profit',
                          _money(netProfit),
                        ],
                        ['Balance sheet', 'Recorded assets', _money(assets)],
                        [
                          'Balance sheet',
                          'Recorded liabilities',
                          _money(liabilities),
                        ],
                        [
                          'Balance sheet',
                          'Opening equity + profit',
                          _money(equity),
                        ],
                        [
                          'Balance sheet',
                          'Assets less liabilities and equity',
                          _money(_number(balance['difference'])),
                        ],
                        [
                          'Cash flow',
                          'Cash and bank closing balance',
                          _money(_number(cashReport['closingCashAndBank'])),
                        ],
                        [
                          'Cash flow',
                          'Cash and bank inflows',
                          _money(_number(cashReport['inflows'])),
                        ],
                        [
                          'Cash flow',
                          'Cash and bank outflows',
                          _money(_number(cashReport['outflows'])),
                        ],
                        ...((insights['cashFlowForecast'] as Map)['forecast']
                                as List)
                            .cast<Map>()
                            .map(
                              (projection) => [
                                'Cash flow forecast',
                                'Expected customer receipts · ${projection['month']}',
                                _money(
                                  _number(
                                    projection['expectedReceiptsByDueDate'],
                                  ),
                                ),
                              ],
                            ),
                        ...((insights['cashFlowForecast'] as Map)['forecast']
                                as List)
                            .cast<Map>()
                            .map(
                              (projection) => [
                                'Cash flow forecast',
                                'Expected supplier payments · ${projection['month']}',
                                _money(
                                  _number(
                                    projection['expectedSupplierPaymentsByDueDate'],
                                  ),
                                ),
                              ],
                            ),
                        ...((insights['cashFlowForecast'] as Map)['forecast']
                                as List)
                            .cast<Map>()
                            .map(
                              (projection) => [
                                'Cash flow forecast',
                                'Projected cash · ${projection['month']}',
                                _money(
                                  _number(projection['projectedEndingCash']),
                                ),
                              ],
                            ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (costCentreReport.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _Panel(
                title: 'Cost centre profit & loss · FY $accountingYear',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Only income and expense journal lines with saved cost-centre allocations are included. Unallocated entries are excluded.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                    _TableCard(
                      headers: const [
                        'Category',
                        'Cost centre',
                        'Income',
                        'Expenses',
                        'Net profit',
                      ],
                      rows: costCentreReport
                          .map<List<String>>(
                            (row) => [
                              '${row['category']}',
                              '${row['center']}',
                              _money(_number(row['income'])),
                              _money(_number(row['expenses'])),
                              _money(_number(row['netProfit'])),
                            ],
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
          if (budgetReport.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _Panel(
                title:
                    'Budget variance · as of ${_date(reportThrough.toIso8601String())}',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Active-period plans are phased evenly by calendar day. Actuals use posted journals; a centre-specific budget includes only explicitly allocated entries.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                    _TableCard(
                      headers: const [
                        'Budget',
                        'Account · centre',
                        'Plan to date',
                        'Actual',
                        'Remaining',
                        'Variance',
                        'Status',
                      ],
                      rows: budgetReport
                          .map<List<String>>(
                            (row) => [
                              '${row['name']}',
                              '${row['account']} · ${row['costCenter']}',
                              _money(_number(row['plannedToDate'])),
                              _money(_number(row['actualToDate'])),
                              _money(_number(row['remainingForPeriod'])),
                              _money(_number(row['favorableVariance'])),
                              '${row['status']}',
                            ],
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
          if (scenarioReports.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _Panel(
                title: 'Scenario comparison · FY $accountingYear',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Optional, memorandum, and reversing entries stay outside the actual books. Scenarios include only their selected voucher types and can include or omit actuals.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                    _TableCard(
                      headers: const [
                        'Scenario',
                        'Actual profit',
                        'Projected profit',
                        'Profit variance',
                        'Cash variance',
                        'Asset variance',
                        'Receivable variance',
                        'Payable variance',
                        'Inventory variance',
                      ],
                      rows: scenarioReports.map<List<String>>((report) {
                        final scenario = report['scenario'] as Map;
                        final actual = report['actual'] as Map;
                        final projected = report['projected'] as Map;
                        final variance = report['variance'] as Map;
                        return [
                          '${scenario['name']}',
                          _money(_number(actual['netProfit'])),
                          _money(_number(projected['netProfit'])),
                          _money(_number(variance['netProfit'])),
                          _money(_number(variance['closingCashAndBank'])),
                          _money(_number(variance['assets'])),
                          _money(_number(variance['receivables'])),
                          _money(_number(variance['payables'])),
                          _money(_number(variance['inventoryValue'])),
                        ];
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PairingQrCode extends StatelessWidget {
  const _PairingQrCode({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    final matrix = qr.QrImage(
      qr.QrCode.fromData(
        data: code,
        errorCorrectLevel: qr.QrErrorCorrectLevel.M,
      ),
    );
    return Container(
      width: 240,
      height: 240,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: CustomPaint(painter: _PairingQrPainter(matrix)),
    );
  }
}

class _PairingQrPainter extends CustomPainter {
  const _PairingQrPainter(this.matrix);
  final qr.QrImage matrix;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(Colors.white, BlendMode.src);
    final count = matrix.moduleCount;
    const quietZone = 4;
    final moduleSize = size.shortestSide / (count + quietZone * 2);
    final originX = (size.width - moduleSize * (count + quietZone * 2)) / 2;
    final originY = (size.height - moduleSize * (count + quietZone * 2)) / 2;
    final dark = Paint()..color = Colors.black;
    for (var row = 0; row < count; row++) {
      for (var column = 0; column < count; column++) {
        if (!matrix.isDark(row, column)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            originX + (column + quietZone) * moduleSize,
            originY + (row + quietZone) * moduleSize,
            moduleSize,
            moduleSize,
          ),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PairingQrPainter oldDelegate) =>
      oldDelegate.matrix != matrix;
}

class _ReportTile extends StatelessWidget {
  const _ReportTile(this.title, this.value, this.note);
  final String title, value, note;
  @override
  Widget build(BuildContext context) => Container(
    width: 250,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(color: muted)),
        const SizedBox(height: 14),
        Text(
          value,
          style: const TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(note, style: const TextStyle(color: muted, fontSize: 12)),
      ],
    ),
  );
}

String _printerPreferenceLabel(Map<String, dynamic> data) {
  final printer = (data['settings'] as Map?)?['printer'] as Map?;
  final name = '${printer?['name'] ?? ''}'.trim();
  final width = '${printer?['receiptWidthMm'] ?? 80}';
  final margin = '${printer?['thermalMarginMm'] ?? 4}';
  return name.isEmpty
      ? 'Choose a default printer or use the Windows picker each time.'
      : '$name · $width mm receipt · $margin mm margin';
}

String _thermalPrintLabel(Map<String, dynamic> data) {
  final printer = (data['settings'] as Map?)?['printer'] as Map?;
  final width = '${printer?['receiptWidthMm'] ?? 80}' == '58' ? 58 : 80;
  return 'Print $width mm';
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.data,
    required this.storageMode,
    required this.storageLocation,
    required this.syncSharingActive,
    required this.automaticBackupError,
    required this.onEditBusiness,
    required this.onBusinessLogo,
    required this.onExchangeRates,
    required this.onRevalueForeignBalances,
    required this.onPrinterSetup,
    required this.onChequeLayout,
    required this.onWhatsApp,
    required this.onMessages,
    required this.onLocalAiInfo,
    required this.onBackup,
    required this.onAutomaticBackup,
    required this.onAutoLock,
    required this.onRestore,
    required this.onImport,
    required this.onReplayTallyHistory,
    required this.onReplayTallySettlements,
    required this.onReplayTallyReturns,
    required this.onReplayTallyStock,
    required this.onReplayTallyStockJournals,
    required this.canReplayTallyHistory,
    required this.onExport,
    required this.onAudit,
    required this.onUsers,
    required this.onRolePermissions,
    required this.canManageUsers,
    required this.onChartOfAccounts,
    required this.onCostCentres,
    required this.onBudgets,
    required this.onScenarios,
    required this.onBankReconciliation,
    required this.canManageAccounts,
    required this.canManageExchangeRates,
    required this.onGstRegistrations,
    required this.canManageGstRegistrations,
    required this.onLocalSync,
    required this.canManageSync,
    required this.onSyncConflicts,
  });
  final Map<String, dynamic> data;
  final String storageMode;
  final String storageLocation;
  final bool syncSharingActive;
  final String? automaticBackupError;
  final VoidCallback onEditBusiness,
      onBusinessLogo,
      onExchangeRates,
      onRevalueForeignBalances,
      onPrinterSetup,
      onChequeLayout,
      onWhatsApp,
      onMessages,
      onLocalAiInfo;
  final VoidCallback onBackup,
      onAutomaticBackup,
      onAutoLock,
      onRestore,
      onImport,
      onReplayTallyHistory,
      onReplayTallySettlements,
      onReplayTallyReturns,
      onReplayTallyStock,
      onReplayTallyStockJournals,
      onExport,
      onAudit;
  final VoidCallback onUsers;
  final VoidCallback onRolePermissions;
  final VoidCallback onChartOfAccounts;
  final VoidCallback onCostCentres;
  final VoidCallback onBudgets;
  final VoidCallback onScenarios;
  final VoidCallback onBankReconciliation;
  final VoidCallback onGstRegistrations;
  final VoidCallback onLocalSync;
  final VoidCallback onSyncConflicts;
  final bool canManageUsers;
  final bool canManageAccounts;
  final bool canManageExchangeRates;
  final bool canManageGstRegistrations;
  final bool canManageSync;
  final bool canReplayTallyHistory;
  @override
  Widget build(BuildContext context) => _PageFrame(
    title: 'Settings',
    subtitle: 'Your workspace and saved data.',
    child: Column(
      children: [
        _SettingAction(
          icon: Icons.lock_clock_outlined,
          title: 'Automatic workspace lock',
          subtitle:
              'Locks after ${(data['settings'] as Map?)?['autoLockMinutes'] ?? 10} minutes of inactivity.',
          onTap: onAutoLock,
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Business profile',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                  color: ink,
                ),
              ),
              const SizedBox(height: 15),
              _SettingLine('Business', data['business']['name'] ?? ''),
              _SettingLine('Quotation logo',
                  '${data['business']['logoPng'] ?? ''}'.isEmpty ? 'None' : 'Configured'),
              _SettingLine('Owner', data['business']['owner'] ?? '—'),
              _SettingLine('Phone', data['business']['phone'] ?? '—'),
              _SettingLine('GSTIN', data['business']['gstin'] ?? '—'),
              _SettingLine('GST state', data['business']['gstState'] ?? '—'),
              _SettingLine('Address', data['business']['address'] ?? '—'),
              _SettingLine(
                'City / PIN',
                '${data['business']['location'] ?? '—'} · ${data['business']['pincode'] ?? '—'}',
              ),
              _SettingLine(
                'Currency',
                data['business']['currency'] == 'INR'
                    ? 'Indian Rupee (₹)'
                    : data['business']['currency'] ?? 'Indian Rupee (₹)',
              ),
              _SettingLine(
                'Financial year starts',
                _financialYearStartLabel(data['business'] as Map? ?? const {}),
              ),
            ],
          ),
        ),
        const SizedBox(height: 15),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Workspace & device status',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                  color: ink,
                ),
              ),
              const SizedBox(height: 10),
              _SettingLine('Storage mode', storageMode),
              _SettingLine('Workspace folder', storageLocation),
              _SettingLine(
                'Local sync',
                syncSharingActive
                    ? 'Sharing while this workspace is unlocked'
                    : 'Not sharing · saved peers may still sync automatically',
              ),
              _SettingLine(
                'Saved devices',
                '${(data['syncPeers'] as List? ?? const []).whereType<Map>().length}',
              ),
              _SettingLine(
                'Automatic backup',
                automaticBackupError == null
                    ? (((data['settings'] as Map?)?['automaticBackupPath']
                                  ?.toString()
                                  .trim()
                                  .isNotEmpty ??
                              false)
                          ? 'Enabled · verified after each save'
                          : 'Off')
                    : 'Last attempt failed · check the drive and folder',
              ),
            ],
          ),
        ),
        const SizedBox(height: 15),
        _SettingAction(
          icon: Icons.storefront_outlined,
          title: 'Edit business profile',
          subtitle: 'Update business name, address, GSTIN, and financial year.',
          onTap: onEditBusiness,
        ),
        _SettingAction(
          icon: Icons.image_outlined,
          title: 'Quotation logo',
          subtitle: 'Choose or remove a PNG/JPEG logo for quotation PDFs.',
          onTap: onBusinessLogo,
        ),
        if (canManageExchangeRates)
          _SettingAction(
            icon: Icons.currency_exchange_outlined,
            title: 'Foreign exchange rates',
            subtitle:
                '${((data['settings'] as Map?)?['exchangeRates'] as List? ?? const []).length} effective-dated rates · vouchers keep their saved rate',
            onTap: onExchangeRates,
          ),
        if (canManageExchangeRates)
          _SettingAction(
            icon: Icons.currency_exchange,
            title: 'Revalue open foreign balances',
            subtitle:
                'Post period-end unrealized FX gain/loss using saved effective-date rates.',
            onTap: onRevalueForeignBalances,
          ),
        _SettingAction(
          icon: Icons.print_outlined,
          title: 'Invoice printer',
          subtitle: _printerPreferenceLabel(data),
          onTap: onPrinterSetup,
        ),
        if (canManageAccounts)
          _SettingAction(
            icon: Icons.receipt_long_outlined,
            title: 'Cheque print alignment',
            subtitle:
                'Paper size and field positions for pre-printed cheques.',
            onTap: onChequeLayout,
          ),
        _SettingAction(
          icon: Icons.save_alt_outlined,
          title: 'Make encrypted backup',
          subtitle: 'Create a verified, self-contained encrypted snapshot in a folder you choose.',
          onTap: onBackup,
        ),
        _SettingAction(
          icon: Icons.backup_outlined,
          title: 'Automatic encrypted backup',
          subtitle: automaticBackupError != null
              ? 'The last backup failed. Check the drive connection and folder path.'
              : ((data['settings'] as Map?)?['automaticBackupPath']
                        ?.toString()
                        .trim()
                        .isNotEmpty ??
                    false)
              ? 'Every save · keeps 5 encrypted versions · ${(data['settings'] as Map)['automaticBackupPath']}'
              : 'Off · choose a local or external folder for a backup on every save.',
          onTap: onAutomaticBackup,
        ),
        _SettingAction(
          icon: Icons.settings_backup_restore_outlined,
          title: 'Restore encrypted backup',
          subtitle: 'Verify backup credentials; an encrypted safety copy is created before replacement.',
          onTap: onRestore,
        ),
        if (canManageSync)
          _SettingAction(
            icon: Icons.devices_outlined,
            title: 'Local device sync',
            subtitle:
                '${(data['syncEvents'] as List? ?? const []).length} sync events · ${(data['syncConflicts'] as List? ?? const []).where((conflict) => conflict is Map && conflict['reviewedAt'] == null).length} conflicts to review',
            onTap: onLocalSync,
          ),
        if (canManageSync &&
            (data['syncConflicts'] as List? ?? const []).isNotEmpty)
          _SettingAction(
            icon: Icons.warning_amber_outlined,
            title: 'Review sync conflicts',
            subtitle:
                '${(data['syncConflicts'] as List).where((conflict) => conflict is Map && conflict['reviewedAt'] == null).length} need review',
            onTap: onSyncConflicts,
          ),
        _SettingAction(
          icon: Icons.upload_file_outlined,
          title: 'Import spreadsheet',
          subtitle: 'Import products, people, transaction history, Tally data, and GST statements.',
          onTap: onImport,
        ),
        if (canReplayTallyHistory)
          _SettingAction(
            icon: Icons.account_balance_outlined,
            title: 'Post reconciled Tally invoices',
            subtitle: 'Replay matched sales and purchases into stock, balances, and accounting.',
            onTap: onReplayTallyHistory,
          ),
        if (canReplayTallyHistory)
          _SettingAction(
            icon: Icons.payments_outlined,
            title: 'Post reconciled Tally settlements',
            subtitle: 'Apply receipts and payments to replayed invoices and cash/bank accounting.',
            onTap: onReplayTallySettlements,
          ),
        if (canReplayTallyHistory)
          _SettingAction(
            icon: Icons.assignment_return_outlined,
            title: 'Post reconciled Tally returns',
            subtitle: 'Replay credit and debit notes as live returns after settlements.',
            onTap: onReplayTallyReturns,
          ),
        if (canReplayTallyHistory)
          _SettingAction(
            icon: Icons.inventory_2_outlined,
            title: 'Post Tally physical stock counts',
            subtitle: 'Apply reconciled Physical Stock vouchers after invoices, settlements, and returns.',
            onTap: onReplayTallyStock,
          ),
        if (canReplayTallyHistory)
          _SettingAction(
            icon: Icons.swap_horiz_outlined,
            title: 'Verify Tally stock transfers',
            subtitle: 'Reconcile supported Stock Journal transfers after physical counts. Total stock and accounting stay unchanged.',
            onTap: onReplayTallyStockJournals,
          ),
        _SettingAction(
          icon: Icons.download_outlined,
          title: 'Export data or report',
          subtitle: 'Save selected data as CSV, Excel, or PDF.',
          onTap: onExport,
        ),
        _SettingAction(
          icon: Icons.chat_outlined,
          title: 'WhatsApp API & reminders',
          subtitle: 'Encrypted credentials and separate customer-balance / overdue reminder schedules. Scheduled sends run while Aangan is open.',
          onTap: onWhatsApp,
        ),
        _SettingAction(
          icon: Icons.mark_chat_unread_outlined,
          title: 'WhatsApp message history',
          subtitle:
              '${(data['whatsappQueue'] as List).length} queued and sent records',
          onTap: onMessages,
        ),
        _SettingAction(
          icon: Icons.auto_awesome_outlined,
          title: 'Offline AI analytics',
          subtitle:
              'On-device business analysis. No API key or internet connection.',
          onTap: onLocalAiInfo,
        ),
        _SettingAction(
          icon: Icons.history,
          title: 'Recent changes',
          subtitle:
              '${(data['audit'] as List).length} actions saved in the audit trail.',
          onTap: onAudit,
        ),
        if (canManageAccounts)
          _SettingAction(
            icon: Icons.account_tree_outlined,
            title: 'Chart of accounts',
            subtitle:
                '${chartOfAccounts(data).length} accounts · add classified ledger accounts.',
            onTap: onChartOfAccounts,
          ),
        if (canManageAccounts)
          _SettingAction(
            icon: Icons.pie_chart_outline,
            title: 'Cost centres and categories',
            subtitle:
                '${(data['costCategories'] as List? ?? const []).length} categories · ${(data['costCenters'] as List? ?? const []).length} centres',
            onTap: onCostCentres,
          ),
        if (canManageAccounts)
          _SettingAction(
            icon: Icons.track_changes_outlined,
            title: 'Budgets',
            subtitle:
                '${(data['budgets'] as List? ?? const []).where((budget) => budget is Map && budget['active'] != false).length} active · set account and cost-centre targets',
            onTap: onBudgets,
          ),
        if (canManageAccounts)
          _SettingAction(
            icon: Icons.science_outlined,
            title: 'Scenario planning',
            subtitle:
                '${(data['scenarios'] as List? ?? const []).where((scenario) => scenario is Map && scenario['active'] != false).length} active · compare optional and reversing entries with actuals',
            onTap: onScenarios,
          ),
        if (canManageAccounts)
          _SettingAction(
            icon: Icons.account_balance_outlined,
            title: 'Bank statement reconciliation',
            subtitle:
                '${(data['bankStatementRows'] as List? ?? const []).where((row) => row is Map && row['status'] != 'Reconciled').length} unmatched · import a statement and match bank entries.',
            onTap: onBankReconciliation,
          ),
        if (canManageGstRegistrations)
          _SettingAction(
            icon: Icons.business_outlined,
            title: 'GST registrations',
            subtitle:
                '${gstRegistrationsForBusiness(data['business'] as Map).length} registrations · manage branch GSTINs and states.',
            onTap: onGstRegistrations,
          ),
        if (canManageUsers)
          _SettingAction(
            icon: Icons.manage_accounts_outlined,
            title: 'Users & access',
            subtitle:
                '${(data['users'] as List).length} accounts · add team members.',
            onTap: onUsers,
          ),
        if (canManageUsers)
          _SettingAction(
            icon: Icons.admin_panel_settings_outlined,
            title: 'Role permissions',
            subtitle:
                'Choose what Managers, Cashiers, and Inventory staff can do.',
            onTap: onRolePermissions,
          ),
      ],
    ),
  );
}

class _SettingLine extends StatelessWidget {
  const _SettingLine(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        SizedBox(
          width: 100,
          child: Text(label, style: const TextStyle(color: muted)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w500, color: ink),
          ),
        ),
      ],
    ),
  );
}

class _SettingAction extends StatelessWidget {
  const _SettingAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    elevation: 0,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: line),
      borderRadius: BorderRadius.circular(15),
    ),
    child: ListTile(
      onTap: onTap,
      leading: Icon(icon, color: green),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w600, color: ink),
      ),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
    ),
  );
}

class _PageFrame extends StatelessWidget {
  const _PageFrame({
    required this.title,
    required this.subtitle,
    required this.child,
    this.action,
  });
  final String title, subtitle;
  final Widget child;
  final Widget? action;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.bold,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(subtitle, style: const TextStyle(color: muted)),
                ],
              ),
            ),
            ?action,
          ],
        ),
        const SizedBox(height: 22),
        child,
      ],
    ),
  );
}

class _TableCard extends StatelessWidget {
  const _TableCard({
    required this.headers,
    required this.rows,
    this.alertRows = const [],
    this.onTap,
    this.onDelete,
  });
  final List<String> headers;
  final List<List<String>> rows;
  final List<bool> alertRows;
  final ValueChanged<int>? onTap;
  final ValueChanged<int>? onDelete;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: line),
    ),
    child: LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: DataTable(
            headingRowColor: WidgetStateProperty.all(const Color(0xFFF7F9F6)),
            columns: [
              ...headers.map(
                (h) => DataColumn(
                  label: Text(
                    h,
                    style: const TextStyle(
                      color: muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (onDelete != null) const DataColumn(label: Text('Actions')),
            ],
            rows: rows
                .asMap()
                .entries
                .map(
                  (entry) => DataRow(
                    onSelectChanged: onTap == null
                        ? null
                        : (_) => onTap!(entry.key),
                    color: WidgetStateProperty.all(
                      alertRows.isNotEmpty && alertRows[entry.key]
                          ? const Color(0xFFFFF8F2)
                          : Colors.white,
                    ),
                    cells: [
                      ...entry.value.map(
                        (text) => DataCell(
                          Text(text, style: const TextStyle(color: ink)),
                        ),
                      ),
                      if (onDelete != null)
                        DataCell(
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(
                              Icons.delete_outline,
                              color: muted,
                            ),
                            onPressed: () => onDelete!(entry.key),
                          ),
                        ),
                    ],
                  ),
                )
                .toList(),
          ),
        ),
      ),
    ),
  );
}

String _id() =>
    '${DateTime.now().microsecondsSinceEpoch}-${(DateTime.now().microsecond % 97)}';
bool _withinReportRange(dynamic value, DateTime? from, DateTime? through) {
  if (from == null && through == null) return true;
  final parsed = DateTime.tryParse('${value ?? ''}');
  if (parsed == null) return false;
  final date = DateTime(parsed.year, parsed.month, parsed.day);
  if (from != null &&
      date.isBefore(DateTime(from.year, from.month, from.day))) {
    return false;
  }
  if (through != null &&
      date.isAfter(DateTime(through.year, through.month, through.day))) {
    return false;
  }
  return true;
}

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse(value?.toString().replaceAll(',', '').trim() ?? '') ?? 0;
String _money(double amount) {
  final symbol = switch (activeCurrency.toUpperCase()) {
    'INR' => '₹',
    'USD' => r'$',
    'GBP' => '£',
    'EUR' => '€',
    final code => '$code ',
  };
  return '$symbol${amount.toStringAsFixed(2)}';
}

String _date(String? value) {
  final d = DateTime.tryParse(value ?? '');
  if (d == null) return '—';
  return '${d.day.toString().padLeft(2, '0')} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}';
}

String _financialYearStartLabel(Map business) {
  final month = (int.tryParse('${business['financialYearStart'] ?? 4}') ?? 4)
      .clamp(1, 12);
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${months[month - 1]} (month $month)';
}

String _normalHeader(String value) =>
    value.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

List<List<String>> _parseCsv(String source) {
  source = source.replaceFirst('\uFEFF', '');
  final delimiterCounts = <String, int>{',': 0, ';': 0, '\t': 0};
  var scanQuoted = false;
  for (var i = 0; i < source.length; i++) {
    final char = source[i];
    if (char == '"') {
      if (scanQuoted && i + 1 < source.length && source[i + 1] == '"') {
        i++;
      } else {
        scanQuoted = !scanQuoted;
      }
    } else if (!scanQuoted && (char == '\n' || char == '\r')) {
      break;
    } else if (!scanQuoted && delimiterCounts.containsKey(char)) {
      delimiterCounts[char] = delimiterCounts[char]! + 1;
    }
  }
  final delimiter = delimiterCounts.entries
      .reduce((a, b) => a.value >= b.value ? a : b)
      .key;
  final result = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < source.length; i++) {
    final char = source[i];
    if (char == '"') {
      if (quoted && i + 1 < source.length && source[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (char == delimiter && !quoted) {
      row.add(cell.toString());
      cell.clear();
    } else if ((char == '\n' || char == '\r') && !quoted) {
      if (char == '\r' && i + 1 < source.length && source[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      if (row.any((v) => v.trim().isNotEmpty)) result.add(row);
      row = <String>[];
    } else {
      cell.write(char);
    }
  }
  if (quoted) throw const FormatException('A quoted value is not closed.');
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    if (row.any((v) => v.trim().isNotEmpty)) result.add(row);
  }
  return result;
}

String dateFormatShort(DateTime d) =>
    '${const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][d.weekday - 1]}, ${_date(d.toIso8601String())}';
