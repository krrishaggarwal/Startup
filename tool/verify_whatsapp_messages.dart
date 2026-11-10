import 'package:startup_app/core/whatsapp_messages.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  check(
    whatsappTemplateDate(DateTime(2026, 4, 3, 18, 20)) == '2026-04-03',
    'Reminder date was not formatted as a stable local calendar date.',
  );
  final due = customerDueTemplateParameters(
    customerName: 'Buyer',
    amount: '2500.00',
    asOfDate: '2026-10-24',
    businessName: 'Aangan',
  );
  check(
    due.length == 3 &&
        due[0] == 'Buyer' &&
        due[1] == '2500.00' &&
        due[2] == 'Aangan · as of 2026-10-24',
    'Customer due template values or their order are incorrect.',
  );
  final reorder = supplierReorderTemplateParameters(
    businessName: 'Aangan',
    productName: 'Rice',
    quantity: '12',
    requestDate: '2026-10-24',
  );
  check(
    reorder.length == 3 &&
        reorder[0] == 'Aangan · 2026-10-24' &&
        reorder[1] == 'Rice' &&
        reorder[2] == '12',
    'Supplier reorder template values or their order are incorrect.',
  );
  print('WhatsApp reminder and reorder template values verified.');
}
