import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/quotation_share.dart';

void main() {
  test(
    'WhatsApp link contains encoded offer details but no delivery claim',
    () {
      final link = quotationWhatsAppLink({
        'number': 'Q-0007',
        'business': 'A&B Traders',
        'validUntil': '2026-12-31',
        'amount': 212.4,
      });
      expect(link.scheme, 'https');
      expect(link.host, 'wa.me');
      expect(link.queryParameters['text'], contains('A&B Traders'));
      expect(link.queryParameters['text'], contains('INR 212.40'));
      expect(link.queryParameters['text'], contains('2026-12-31'));
      expect(link.queryParameters['text'], isNot(contains('sent')));
      expect(link.queryParameters['text'], isNot(contains('delivered')));
    },
  );

  test('sharing rejects incomplete saved offers', () {
    expect(
      () => quotationWhatsAppLink({'number': 'Q-1'}),
      throwsFormatException,
    );
  });
}
