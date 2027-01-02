import 'package:flutter/material.dart';

import '../core/gst_registrations.dart';
import '../core/pricing.dart';
import '../core/quotations.dart';
import '../core/transactions.dart';

class QuotationPage extends StatefulWidget {
  const QuotationPage({
    super.key,
    required this.quotations,
    required this.canManage,
    this.canExport = false,
    required this.onCreate,
    required this.onEdit,
    required this.onStatus,
    this.onExport,
    this.onPrint,
    this.onShareWhatsApp,
    this.onConvert,
  });

  final List<Map<String, dynamic>> quotations;
  final bool canManage;
  final bool canExport;
  final VoidCallback onCreate;
  final ValueChanged<Map<String, dynamic>> onEdit;
  final void Function(Map<String, dynamic>, String) onStatus;
  final ValueChanged<Map<String, dynamic>>? onExport;
  final ValueChanged<Map<String, dynamic>>? onPrint;
  final ValueChanged<Map<String, dynamic>>? onShareWhatsApp;
  final ValueChanged<Map<String, dynamic>>? onConvert;

  @override
  State<QuotationPage> createState() => _QuotationPageState();
}

class _QuotationPageState extends State<QuotationPage> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final shown = widget.quotations.where((quote) {
      final text = [
        quote['number'],
        quote['contact'],
        quote['status'],
        for (final line in quote['items'] as List? ?? const [])
          if (line is Map) line['product'],
      ].join(' ').toLowerCase();
      return text.contains(query.toLowerCase().trim());
    }).toList();
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Quotations',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
                Text('Prepare offers without changing stock or accounts.'),
              ],
            ),
            if (widget.canManage)
              FilledButton.icon(
                onPressed: widget.onCreate,
                icon: const Icon(Icons.add),
                label: const Text('New quotation'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'Quotations are stored on this device. Paired-device sync does not include them yet.',
          style: TextStyle(color: Colors.brown),
        ),
        if (widget.canExport && widget.onShareWhatsApp != null)
          const Text(
            'WhatsApp sharing saves a PDF and opens a prepared message. Choose the recipient, attach the PDF, and press Send yourself. Delivery is not verified.',
            style: TextStyle(color: Colors.brown),
          ),
        const SizedBox(height: 16),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search quotation, customer, or product',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (value) => setState(() => query = value),
        ),
        const SizedBox(height: 16),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              widget.quotations.isEmpty
                  ? 'No quotations yet. Create one to send a non-posting offer.'
                  : 'No quotations match that search.',
            ),
          ),
        for (final quote in shown)
          Card(
            child: ListTile(
              title: Text('${quote['number']} · ${quote['contact']}'),
              subtitle: Text(
                'Valid until ${quote['validUntil']} · ${quotationEffectiveStatus(quote, asOf: DateTime.now())} · ₹${(quote['amount'] as num).toStringAsFixed(2)}',
              ),
              onTap: () => _showDetails(context, quote),
              trailing: (widget.canManage || widget.canExport)
                  ? _actions(quote)
                  : null,
            ),
          ),
      ],
    );
  }

  Widget? _actions(Map<String, dynamic> quote) {
    final status = quotationEffectiveStatus(quote, asOf: DateTime.now());
    final actions = !widget.canManage
        ? <String>[]
        : switch (status) {
            'Draft' => ['Edit', 'Sent', 'Lost'],
            'Sent' => ['Accepted', 'Lost'],
            _ => <String>[],
          };
    if (widget.canManage &&
        status == 'Accepted' &&
        '${quote['convertedOrderId'] ?? ''}'.isEmpty &&
        widget.onConvert != null) {
      actions.add('Convert to sales order');
    }
    if (actions.isEmpty && !widget.canExport) return null;
    return PopupMenuButton<String>(
      tooltip: 'Quotation actions',
      onSelected: (action) {
        if (action == 'Export PDF') {
          widget.onExport?.call(quote);
        } else if (action == 'Print PDF') {
          widget.onPrint?.call(quote);
        } else if (action == 'Share via WhatsApp') {
          widget.onShareWhatsApp?.call(quote);
        } else if (action == 'Convert to sales order') {
          widget.onConvert?.call(quote);
        } else if (action == 'Edit') {
          widget.onEdit(quote);
        } else {
          widget.onStatus(quote, action);
        }
      },
      itemBuilder: (_) => [
        if (widget.canExport) ...[
          const PopupMenuItem(value: 'Export PDF', child: Text('Export PDF')),
          const PopupMenuItem(value: 'Print PDF', child: Text('Print PDF')),
          if (widget.onShareWhatsApp != null)
            const PopupMenuItem(
              value: 'Share via WhatsApp',
              child: Text('Share via WhatsApp'),
            ),
        ],
        for (final action in actions)
          PopupMenuItem(
            value: action,
            child: Text(
              action == 'Sent'
                  ? 'Mark sent'
                  : action == 'Accepted'
                  ? 'Mark accepted'
                  : action == 'Lost'
                  ? 'Mark lost'
                  : action,
            ),
          ),
      ],
    );
  }

  void _showDetails(BuildContext context, Map<String, dynamic> quote) {
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Quotation ${quote['number']}'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Customer: ${quote['contact']}'),
                Text('Valid until: ${quote['validUntil']}'),
                if ('${quote['convertedOrderId'] ?? ''}'.isNotEmpty)
                  Text(
                    'Converted to sales order ${quote['convertedOrderNumber'] ?? quote['convertedOrderId']}',
                  ),
                Text(
                  'Status: ${quotationEffectiveStatus(quote, asOf: DateTime.now())}',
                ),
                const SizedBox(height: 12),
                for (final line in quote['items'] as List? ?? const [])
                  if (line is Map)
                    Text(
                      '${line['product']} · ${line['quantity']} × ₹${line['unitPrice']} · Discount ₹${line['discount']} · GST ${line['taxRate']}%',
                    ),
                const SizedBox(height: 12),
                Text(
                  'Taxable ₹${quote['subtotal']} · CGST ₹${quote['cgst']} · SGST ₹${quote['sgst']} · IGST ₹${quote['igst']}',
                ),
                Text(
                  'Total ₹${quote['amount']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if ('${quote['note'] ?? ''}'.isNotEmpty)
                  Text('Note: ${quote['note']}'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class QuotationEditor extends StatefulWidget {
  const QuotationEditor({
    super.key,
    required this.data,
    required this.actor,
    this.initial,
    this.documentLabel = 'quotation',
  });

  final Map<String, dynamic> data;
  final String actor;
  final Map<String, dynamic>? initial;
  final String documentLabel;

  @override
  State<QuotationEditor> createState() => _QuotationEditorState();
}

class _QuotationEditorState extends State<QuotationEditor> {
  late final customers = (widget.data['contacts'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => row['type'] == 'Customer')
      .toList();
  late final products = (widget.data['products'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  late final registrations = gstRegistrationsForBusiness(
    widget.data['business'] as Map? ?? const {},
  );
  late String customerId =
      '${widget.initial?['contactId'] ?? customers.first['id']}';
  late String businessGstin =
      '${widget.initial?['businessGstin'] ?? registrations.firstOrNull?['gstin'] ?? ''}';
  late String productId = '${products.first['id']}';
  late DateTime validUntil =
      DateTime.tryParse('${widget.initial?['validUntil'] ?? ''}') ??
      DateTime.now().add(const Duration(days: 30));
  late final lines = <TransactionLineInput>[
    for (final line in widget.initial?['items'] as List? ?? const [])
      if (line is Map)
        TransactionLineInput(
          productId: '${line['productId']}',
          quantity: (line['quantity'] as num).toDouble(),
          unitPrice: (line['unitPrice'] as num).toDouble(),
          discount: (line['discount'] as num).toDouble(),
          priceSource: line['priceSource']?.toString(),
        ),
  ];
  final quantity = TextEditingController(text: '1');
  final price = TextEditingController();
  final discount = TextEditingController(text: '0');
  late final note = TextEditingController(
    text: '${widget.initial?['note'] ?? ''}',
  );
  String? error;
  String priceSource = 'Product default';

  @override
  void initState() {
    super.initState();
    _setProductPrice();
  }

  void _setProductPrice() {
    final selected = resolveSalePrice(
      widget.data,
      customerId: customerId,
      productId: productId,
      at: DateTime.now(),
    );
    price.text = '${selected.price}';
    priceSource = selected.source;
  }

  @override
  void dispose() {
    quantity.dispose();
    price.dispose();
    discount.dispose();
    note.dispose();
    super.dispose();
  }

  void _addLine() {
    final qty = double.tryParse(quantity.text.trim());
    final rate = double.tryParse(price.text.trim());
    final cut = double.tryParse(discount.text.trim());
    if (qty == null ||
        rate == null ||
        cut == null ||
        !qty.isFinite ||
        !rate.isFinite ||
        !cut.isFinite ||
        qty <= 0 ||
        rate < 0 ||
        cut < 0 ||
        cut > qty * rate) {
      setState(
        () => error = 'Enter a positive quantity and valid price and discount.',
      );
      return;
    }
    setState(() {
      lines.add(
        TransactionLineInput(
          productId: productId,
          quantity: qty,
          unitPrice: rate,
          discount: cut,
          priceSource: priceSource,
        ),
      );
      quantity.text = '1';
      discount.text = '0';
      _setProductPrice();
      error = null;
    });
  }

  void _save() {
    if (lines.isEmpty) {
      setState(() => error = 'Add at least one product.');
      return;
    }
    try {
      calculateTransactionPreview(
        data: widget.data,
        kind: 'sale',
        contactId: customerId,
        businessGstin: businessGstin,
        lines: lines,
        enforceAvailableStock: false,
      );
      final now = DateTime.now();
      if (DateTime(
        validUntil.year,
        validUntil.month,
        validUntil.day,
      ).isBefore(DateTime(now.year, now.month, now.day))) {
        throw const FormatException('Choose today or a later validity date.');
      }
      Navigator.pop(
        context,
        QuotationInput(
          customerId: customerId,
          businessGstin: businessGstin,
          lines: List.unmodifiable(lines),
          createdAt: now,
          validUntil: validUntil,
          actor: widget.actor,
          note: note.text.trim(),
        ),
      );
    } on FormatException catch (caught) {
      setState(() => error = caught.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    TransactionPreview? preview;
    try {
      if (lines.isNotEmpty) {
        preview = calculateTransactionPreview(
          data: widget.data,
          kind: 'sale',
          contactId: customerId,
          businessGstin: businessGstin,
          lines: lines,
          enforceAvailableStock: false,
        );
      }
    } on FormatException catch (caught) {
      error ??= caught.message;
    }
    return AlertDialog(
      title: Text(
        widget.initial == null
            ? 'New ${widget.documentLabel}'
            : 'Edit draft ${widget.documentLabel}',
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: customerId,
                decoration: const InputDecoration(labelText: 'Customer'),
                items: [
                  for (final customer in customers)
                    DropdownMenuItem(
                      value: '${customer['id']}',
                      child: Text('${customer['name']}'),
                    ),
                ],
                onChanged: (value) => setState(() {
                  customerId = value ?? customerId;
                  _setProductPrice();
                }),
              ),
              if (registrations.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: businessGstin,
                  decoration: const InputDecoration(
                    labelText: 'Business GST registration',
                  ),
                  items: [
                    for (final registration in registrations)
                      DropdownMenuItem(
                        value: '${registration['gstin']}',
                        child: Text('${registration['name']}'),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => businessGstin = value ?? businessGstin),
                ),
              DropdownButtonFormField<String>(
                initialValue: productId,
                decoration: const InputDecoration(labelText: 'Product'),
                items: [
                  for (final product in products)
                    DropdownMenuItem(
                      value: '${product['id']}',
                      child: Text('${product['name']} · ${product['unit']}'),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    productId = value;
                    _setProductPrice();
                  });
                },
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: quantity,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Quantity'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: price,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Unit price',
                      ),
                      onChanged: (_) =>
                          setState(() => priceSource = 'Manual override'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: discount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Line discount',
                      ),
                    ),
                  ),
                ],
              ),
              Text('Price source: $priceSource'),
              TextButton.icon(
                onPressed: _addLine,
                icon: const Icon(Icons.add),
                label: const Text('Add product'),
              ),
              for (var index = 0; index < lines.length; index++)
                ListTile(
                  title: Text(
                    '${products.firstWhere((row) => row['id'] == lines[index].productId)['name']} × ${lines[index].quantity}',
                  ),
                  subtitle: Text(
                    '₹${lines[index].unitPrice} per unit · ₹${lines[index].discount} discount · ${lines[index].priceSource ?? 'Price not tagged'}',
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove line',
                    onPressed: () => setState(() => lines.removeAt(index)),
                    icon: const Icon(Icons.close),
                  ),
                ),
              if (preview != null)
                Text(
                  'Taxable ₹${preview.subtotal.toStringAsFixed(2)} · CGST ₹${preview.cgst.toStringAsFixed(2)} · SGST ₹${preview.sgst.toStringAsFixed(2)} · IGST ₹${preview.igst.toStringAsFixed(2)} · Total ₹${preview.total.toStringAsFixed(2)}',
                ),
              TextButton.icon(
                onPressed: () async {
                  final today = DateUtils.dateOnly(DateTime.now());
                  final chosen = await showDatePicker(
                    context: context,
                    initialDate: validUntil,
                    firstDate: today,
                    lastDate: DateTime(2100),
                  );
                  if (chosen != null) setState(() => validUntil = chosen);
                },
                icon: const Icon(Icons.event),
                label: Text(
                  'Valid until ${validUntil.year}-${validUntil.month.toString().padLeft(2, '0')}-${validUntil.day.toString().padLeft(2, '0')}',
                ),
              ),
              TextField(
                controller: note,
                decoration: const InputDecoration(
                  labelText: 'Terms or note (optional)',
                ),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save draft')),
      ],
    );
  }
}
