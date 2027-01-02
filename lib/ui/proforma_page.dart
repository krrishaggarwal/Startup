import 'package:flutter/material.dart';

class ProformaPage extends StatelessWidget {
  const ProformaPage({
    super.key,
    required this.proformas,
    required this.canManage,
    required this.canExport,
    required this.onCreate,
    required this.onEdit,
    required this.onExport,
  });

  final List<Map<String, dynamic>> proformas;
  final bool canManage;
  final bool canExport;
  final VoidCallback onCreate;
  final ValueChanged<Map<String, dynamic>> onEdit;
  final ValueChanged<Map<String, dynamic>> onExport;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Proforma invoices',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              Text(
                'Prepare a non-posting invoice preview without changing accounts or stock.',
              ),
            ],
          ),
          if (canManage)
            FilledButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add),
              label: const Text('New proforma invoice'),
            ),
        ],
      ),
      const SizedBox(height: 12),
      const Text(
        'Proformas are saved on this device. Paired-device sync does not include them yet.',
        style: TextStyle(color: Colors.brown),
      ),
      const SizedBox(height: 16),
      if (proformas.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Text(
            'No proforma invoices yet. Create a draft to preview a customer offer.',
          ),
        ),
      for (final document in proformas)
        Card(
          child: ListTile(
            title: Text('${document['number']} · ${document['contact']}'),
            subtitle: Text(
              'Valid until ${document['validUntil']} · ₹${(document['amount'] as num).toStringAsFixed(2)} · Draft',
            ),
            trailing: (canManage || canExport)
                ? PopupMenuButton<String>(
                    tooltip: 'Proforma actions',
                    onSelected: (action) {
                      if (action == 'Edit') onEdit(document);
                      if (action == 'Export PDF') onExport(document);
                    },
                    itemBuilder: (_) => [
                      if (canManage)
                        const PopupMenuItem(value: 'Edit', child: Text('Edit')),
                      if (canExport)
                        const PopupMenuItem(
                          value: 'Export PDF',
                          child: Text('Export PDF'),
                        ),
                    ],
                  )
                : null,
          ),
        ),
    ],
  );
}
