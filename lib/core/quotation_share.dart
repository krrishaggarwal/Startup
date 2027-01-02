/// Builds a manual WhatsApp handoff. Opening this link never sends a message.
Uri quotationWhatsAppLink(Map quotation) {
  final number = '${quotation['number'] ?? ''}'.trim();
  final business = '${quotation['business'] ?? ''}'.trim();
  final validUntil = '${quotation['validUntil'] ?? ''}'.trim();
  final amount = quotation['amount'];
  if (number.isEmpty ||
      business.isEmpty ||
      validUntil.isEmpty ||
      amount is! num ||
      !amount.isFinite ||
      amount < 0) {
    throw const FormatException('Quotation details are incomplete.');
  }
  final message =
      'Quotation $number from $business. '
      'Total INR ${amount.toStringAsFixed(2)}. Valid until $validUntil. '
      'Please review the PDF attachment.';
  return Uri.https('wa.me', '/', {'text': message});
}
