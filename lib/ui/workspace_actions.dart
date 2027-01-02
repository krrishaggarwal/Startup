import 'package:flutter/material.dart';

class WorkspaceActions extends StatelessWidget {
  const WorkspaceActions({
    super.key,
    required this.permissions,
    required this.onSelected,
  });

  final Set<String> permissions;
  final ValueChanged<String> onSelected;

  static const _actions = [
    ('sale', 'New sale', 'sales'),
    ('quotation', 'New quotation', 'sales'),
    ('purchase', 'New purchase', 'purchases'),
    ('payment', 'Record payment', 'payments'),
    ('expense', 'Record expense', 'expenses'),
    ('product', 'Add product', 'editProducts'),
    ('contact', 'Add person', 'editContacts'),
  ];

  @override
  Widget build(BuildContext context) {
    final actions = _actions
        .where((action) => permissions.contains(action.$3))
        .toList();
    if (actions.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: 'Create or record',
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final action in actions)
          PopupMenuItem(value: action.$1, child: Text(action.$2)),
      ],
      child: const Padding(
        padding: EdgeInsets.all(12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add, size: 20),
            SizedBox(width: 4),
            Text('New'),
            Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}
