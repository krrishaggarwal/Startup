import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/ui/proforma_page.dart';

void main() {
  testWidgets('proforma actions follow sales and export permissions', (
    tester,
  ) async {
    final document = <String, dynamic>{
      'id': 'pf-1',
      'number': 'PF-0001',
      'contact': 'Customer',
      'validUntil': '2026-12-31',
      'amount': 212.4,
    };
    var created = 0;
    var edited = 0;
    var exported = 0;
    Widget page(bool manage, bool export) => MaterialApp(
      home: Scaffold(
        body: ProformaPage(
          proformas: [document],
          canManage: manage,
          canExport: export,
          onCreate: () => created++,
          onEdit: (_) => edited++,
          onExport: (_) => exported++,
        ),
      ),
    );
    await tester.pumpWidget(page(false, false));
    expect(find.text('New proforma invoice'), findsNothing);
    expect(find.byTooltip('Proforma actions'), findsNothing);
    await tester.pumpWidget(page(true, false));
    await tester.tap(find.text('New proforma invoice'));
    expect(created, 1);
    await tester.tap(find.byTooltip('Proforma actions'));
    await tester.pumpAndSettle();
    expect(find.text('Export PDF'), findsNothing);
    await tester.tap(find.text('Edit'));
    expect(edited, 1);
    await tester.pumpWidget(page(false, true));
    await tester.tap(find.byTooltip('Proforma actions'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsNothing);
    await tester.tap(find.text('Export PDF'));
    expect(exported, 1);
  });
}
