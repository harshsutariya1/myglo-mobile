import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myglo/src/core/payments/payment_sheet_gateway.dart';

const _request = PaymentSheetRequest(clientSecret: 'pi_test_secret', livemode: false);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a build without a publishable key says payments are unavailable', () async {
    final gateway = StripePaymentSheetGateway(publishableKey: null, appleMerchantId: null);
    expect(gateway.isConfigured, isFalse);
    final result = await gateway.present(_request);
    expect(result.outcome, PaymentSheetOutcome.failed);
    expect(result.message, contains("aren't set up"));
  });

  test('a broken payment screen is a failed payment, never an unhandled error', () async {
    const channel = MethodChannel('flutter.stripe/payments');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => throw PlatformException(code: 'boom'));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final result = await StripePaymentSheetGateway(publishableKey: 'pk_test_1').present(_request);
    expect(result.outcome, PaymentSheetOutcome.failed);
    expect(result.code, 'sheet_unavailable');
    expect(result.message, "We couldn't open the payment screen. Please try again.");
  });
}
