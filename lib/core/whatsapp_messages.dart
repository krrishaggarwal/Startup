/// Produces positional Meta template values for customer balance reminders.
/// The three-variable template remains compatible with existing approvals:
/// name, amount, and business name with the as-of date.
List<String> customerDueTemplateParameters({
  required String customerName,
  required String amount,
  required String asOfDate,
  required String businessName,
}) => [customerName, amount, '$businessName · as of $asOfDate'];

/// Produces positional Meta template values for supplier reorder requests.
/// The approved three-variable template remains compatible: business plus
/// request date, product, and quantity.
List<String> supplierReorderTemplateParameters({
  required String businessName,
  required String productName,
  required String quantity,
  required String requestDate,
}) => ['$businessName · $requestDate', productName, quantity];

String whatsappTemplateDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
