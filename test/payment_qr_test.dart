import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/domain/studio_payment_details.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_widgets.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  const reference = 'BBS-2027-0042';

  group('QR payload', () {
    test('names the payee, bank, account and booking reference', () {
      final payload = studioPayment.qrPayload(reference);

      expect(payload, contains('Pay to: ${studioPayment.accountName}'));
      expect(payload, contains('Bank: ${studioPayment.bank}'));
      expect(payload, contains('Account no: ${studioPayment.accountNumber}'));
      expect(payload, contains('Reference: $reference'));
    });

    test('sample details say so inside the code, real ones do not', () {
      const real = StudioPaymentDetails(
        accountName: 'Studio',
        bank: 'Bank',
        accountNumber: '1',
      );

      expect(studioPayment.isSample, isTrue);
      expect(studioPayment.qrPayload(reference), contains('DO NOT TRANSFER'));
      expect(real.qrPayload(reference), isNot(contains('DO NOT TRANSFER')));
    });

    test('is plain text, not a DuitNow payment code', () {
      // DuitNow / EMVCo codes start with "000201". A scan of ours only shows
      // the details and can never start a transfer.
      expect(studioPayment.qrPayload(reference), isNot(startsWith('000201')));
    });

    test('fits in a QR code that a phone can scan', () {
      final validation = QrValidator.validate(
        data: studioPayment.qrPayload(reference),
        errorCorrectionLevel: QrErrorCorrectLevel.L,
      );

      expect(validation.status, QrValidationStatus.valid);
    });
  });

  testWidgets('the payment card shows a real QR that matches the details', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: QrPaymentCard(reference: reference),
          ),
        ),
      ),
    );

    final qr = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(qr.semanticsLabel, contains(studioPayment.payeeLabel));
    expect(find.byIcon(Icons.qr_code_2), findsNothing);
    expect(find.text(studioPayment.accountName), findsOneWidget);
    expect(find.text(studioPayment.bank), findsOneWidget);
    expect(find.text(studioPayment.accountNumber), findsOneWidget);
    expect(find.text(reference), findsOneWidget);
    expect(find.text('Sample payment details for testing'), findsOneWidget);
  });
}
