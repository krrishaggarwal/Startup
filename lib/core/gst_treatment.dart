const gstTreatmentOptions = ['Taxable', 'Nil-rated', 'Exempt', 'Non-GST'];

/// Keeps non-taxable supply categories separate from tax rate and place of
/// supply, which are independent invoice attributes.
String gstTreatment(Map productOrLine) {
  final saved = '${productOrLine['gstTreatment'] ?? ''}'.trim();
  if (gstTreatmentOptions.contains(saved)) return saved;
  final rate = productOrLine['taxRate'] ?? productOrLine['tax'] ?? 0;
  final parsedRate = rate is num ? rate.toDouble() : double.tryParse('$rate');
  // Older workspaces only had a rate field. Preserve zero-rate lines as
  // reviewable nil-rated supplies instead of inventing an exempt/non-GST type.
  return parsedRate == 0 ? 'Nil-rated' : 'Taxable';
}

double effectiveGstRate(Map product) =>
    gstTreatment(product) == 'Taxable' ? _number(product['tax']) : 0;

double _number(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}
