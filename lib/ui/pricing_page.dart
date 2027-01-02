import 'package:flutter/material.dart';

class PricingPage extends StatefulWidget {
  const PricingPage({
    super.key,
    required this.data,
    this.currency = 'INR',
    required this.canManage,
    required this.onSaveList,
    required this.onAssignList,
    required this.onSaveCustomerPrice,
  });

  final Map<String, dynamic> data;
  final String currency;
  final bool canManage;
  final Future<void> Function(String?, String, String, String?, String, double)
  onSaveList;
  final Future<void> Function(String, String?) onAssignList;
  final Future<void> Function(String?, String, String, double, String, String?)
  onSaveCustomerPrice;

  @override
  State<PricingPage> createState() => _PricingPageState();
}

class _PricingPageState extends State<PricingPage> {
  final name = TextEditingController();
  final listFrom = TextEditingController();
  final listUntil = TextEditingController();
  final listPrice = TextEditingController();
  final ratePrice = TextEditingController();
  final rateFrom = TextEditingController();
  final rateUntil = TextEditingController();
  String? listId;
  String? listProductId;
  String? assignmentCustomerId;
  String? assignmentListId;
  String? rateId;
  String? rateCustomerId;
  String? rateProductId;
  String? error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    listFrom.text = today;
    rateFrom.text = today;
  }

  @override
  void dispose() {
    for (final controller in [
      name,
      listFrom,
      listUntil,
      listPrice,
      ratePrice,
      rateFrom,
      rateUntil,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final products = (widget.data['products'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final customers = (widget.data['contacts'] as List? ?? const [])
        .whereType<Map>()
        .where((row) => row['type'] == 'Customer')
        .toList();
    final lists = (widget.data['priceLists'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final rates = (widget.data['customerPrices'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    listProductId ??= products.firstOrNull?['id']?.toString();
    assignmentCustomerId ??= customers.firstOrNull?['id']?.toString();
    final assignments =
        (widget.data['customerPriceListAssignments'] as List? ?? const [])
            .whereType<Map>()
            .where((row) => row['customerId'] == assignmentCustomerId)
            .toList();
    assignmentListId ??= assignments.firstOrNull?['listId']?.toString();
    rateCustomerId ??= customers.firstOrNull?['id']?.toString();
    rateProductId ??= products.firstOrNull?['id']?.toString();
    Widget field(
      String label,
      TextEditingController controller, {
      bool numeric = false,
    }) => TextField(
      controller: controller,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(labelText: label),
    );
    Widget section(String title, List<Widget> children) => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Price lists & customer prices',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        const Text(
          'Price selection: customer price → assigned valid list → product default. Dates are inclusive. Sales users can override a selected price in document entry.',
        ),
        const SizedBox(height: 12),
        if (error != null)
          Text(error!, style: const TextStyle(color: Colors.red)),
        if (widget.canManage && products.isNotEmpty)
          section('Reusable price lists', [
            DropdownButtonFormField<String>(
              initialValue: listId ?? '',
              decoration: const InputDecoration(labelText: 'List to edit'),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('New price list'),
                ),
                for (final row in lists)
                  DropdownMenuItem(
                    value: '${row['id']}',
                    child: Text('${row['name']}'),
                  ),
              ],
              onChanged: (value) => setState(() {
                listId = value == null || value.isEmpty ? null : value;
                final selected = lists
                    .where((row) => row['id'] == listId)
                    .firstOrNull;
                name.text = '${selected?['name'] ?? ''}';
                listFrom.text = '${selected?['validFrom'] ?? listFrom.text}';
                listUntil.text = '${selected?['validUntil'] ?? ''}';
                final prices = selected?['prices'] as Map? ?? const {};
                listPrice.text = '${prices[listProductId] ?? ''}';
              }),
            ),
            field('List name', name),
            field('Effective from (YYYY-MM-DD)', listFrom),
            field('Valid until (YYYY-MM-DD, optional)', listUntil),
            DropdownButtonFormField<String>(
              initialValue: listProductId,
              decoration: const InputDecoration(labelText: 'Product'),
              items: [
                for (final row in products)
                  DropdownMenuItem(
                    value: '${row['id']}',
                    child: Text('${row['name']}'),
                  ),
              ],
              onChanged: (value) => setState(() {
                listProductId = value;
                final selected = lists
                    .where((row) => row['id'] == listId)
                    .firstOrNull;
                listPrice.text =
                    '${(selected?['prices'] as Map? ?? const {})[value] ?? ''}';
              }),
            ),
            field('Unit price (${widget.currency})', listPrice, numeric: true),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                final value = double.tryParse(listPrice.text.trim());
                if (value == null || listProductId == null) {
                  setState(
                    () => error = 'Enter a valid list price and product.',
                  );
                  return;
                }
                setState(() => error = null);
                widget.onSaveList(
                  listId,
                  name.text,
                  listFrom.text.trim(),
                  listUntil.text.trim().isEmpty ? null : listUntil.text.trim(),
                  listProductId!,
                  value,
                );
              },
              child: const Text('Save price list'),
            ),
          ]),
        if (widget.canManage && customers.isNotEmpty && lists.isNotEmpty)
          section('Assign a list to a customer', [
            DropdownButtonFormField<String>(
              initialValue: assignmentCustomerId,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: [
                for (final row in customers)
                  DropdownMenuItem(
                    value: '${row['id']}',
                    child: Text('${row['name']}'),
                  ),
              ],
              onChanged: (value) => setState(() {
                assignmentCustomerId = value;
                final selected =
                    (widget.data['customerPriceListAssignments'] as List? ??
                            const [])
                        .whereType<Map>()
                        .where((row) => row['customerId'] == value)
                        .firstOrNull;
                assignmentListId = '${selected?['listId'] ?? ''}';
              }),
            ),
            DropdownButtonFormField<String>(
              key: ValueKey('assigned-list-$assignmentCustomerId'),
              initialValue: assignmentListId ?? '',
              decoration: const InputDecoration(labelText: 'Price list'),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Use product defaults'),
                ),
                for (final row in lists)
                  DropdownMenuItem(
                    value: '${row['id']}',
                    child: Text('${row['name']}'),
                  ),
              ],
              onChanged: (value) => setState(() => assignmentListId = value),
            ),
            FilledButton(
              onPressed: () {
                if (assignmentCustomerId != null) {
                  widget.onAssignList(
                    assignmentCustomerId!,
                    assignmentListId == '' ? null : assignmentListId,
                  );
                }
              },
              child: const Text('Assign list'),
            ),
          ]),
        if (widget.canManage && customers.isNotEmpty && products.isNotEmpty)
          section('Customer-specific product price', [
            DropdownButtonFormField<String>(
              initialValue: rateId ?? '',
              decoration: const InputDecoration(labelText: 'Rate to edit'),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('New customer price'),
                ),
                for (final row in rates)
                  DropdownMenuItem(
                    value: '${row['id']}',
                    child: Text('${row['customerId']} · ${row['productId']}'),
                  ),
              ],
              onChanged: (value) => setState(() {
                rateId = value == null || value.isEmpty ? null : value;
                final selected = rates
                    .where((row) => row['id'] == rateId)
                    .firstOrNull;
                if (selected != null) {
                  rateCustomerId = '${selected['customerId']}';
                  rateProductId = '${selected['productId']}';
                  ratePrice.text = '${selected['price']}';
                  rateFrom.text = '${selected['validFrom']}';
                  rateUntil.text = '${selected['validUntil'] ?? ''}';
                }
              }),
            ),
            DropdownButtonFormField<String>(
              initialValue: rateCustomerId,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: [
                for (final row in customers)
                  DropdownMenuItem(
                    value: '${row['id']}',
                    child: Text('${row['name']}'),
                  ),
              ],
              onChanged: (value) => setState(() => rateCustomerId = value),
            ),
            DropdownButtonFormField<String>(
              initialValue: rateProductId,
              decoration: const InputDecoration(labelText: 'Product'),
              items: [
                for (final row in products)
                  DropdownMenuItem(
                    value: '${row['id']}',
                    child: Text('${row['name']}'),
                  ),
              ],
              onChanged: (value) => setState(() => rateProductId = value),
            ),
            field('Unit price (${widget.currency})', ratePrice, numeric: true),
            field('Effective from (YYYY-MM-DD)', rateFrom),
            field('Valid until (YYYY-MM-DD, optional)', rateUntil),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                final value = double.tryParse(ratePrice.text.trim());
                if (value == null ||
                    rateCustomerId == null ||
                    rateProductId == null) {
                  setState(
                    () => error =
                        'Enter a valid customer price, customer and product.',
                  );
                  return;
                }
                setState(() => error = null);
                widget.onSaveCustomerPrice(
                  rateId,
                  rateCustomerId!,
                  rateProductId!,
                  value,
                  rateFrom.text.trim(),
                  rateUntil.text.trim().isEmpty ? null : rateUntil.text.trim(),
                );
              },
              child: const Text('Save customer price'),
            ),
          ]),
        section('Saved pricing', [
          if (lists.isEmpty && rates.isEmpty)
            const Text('No pricing rules yet. Product defaults apply.'),
          for (final row in lists)
            Text(
              '${row['name']} · ${row['validFrom']} to ${row['validUntil'] == '' ? 'open-ended' : row['validUntil']} · ${(row['prices'] as Map? ?? const {}).length} products',
            ),
          for (final row in rates)
            Text(
              '${row['customerId']} · ${row['productId']} · ${widget.currency} ${row['price']} · ${row['validFrom']} to ${row['validUntil'] == '' ? 'open-ended' : row['validUntil']}',
            ),
        ]),
      ],
    );
  }
}
