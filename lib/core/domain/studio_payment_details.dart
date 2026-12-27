/// Where customers send QR and bank-transfer payments.
///
/// The studio hasn't supplied its real DuitNow QR or bank account yet, so
/// these are sample details for testing ([isSample] is true). When the real
/// ones arrive, change them here and set [isSample] to false: the QR code,
/// the bank details on the payment screen and the admin's payment checks all
/// read from this one place.
class StudioPaymentDetails {
  const StudioPaymentDetails({
    required this.accountName,
    required this.bank,
    required this.accountNumber,
    this.isSample = false,
  });

  final String accountName;
  final String bank;
  final String accountNumber;
  final bool isSample;

  /// "Blackbox Studio (Maybank)", for the admin's checks and messages.
  String get payeeLabel => '$accountName ($bank)';

  /// The text inside the QR code. Scanning it shows the payee, account and
  /// booking reference, so the customer can check them before paying in
  /// their banking app. It is plain text, not a DuitNow payment code, so a
  /// scan can never start a transfer on its own.
  String qrPayload(String reference) => [
    'Pay to: $accountName',
    'Bank: $bank',
    'Account no: $accountNumber',
    'Reference: $reference',
    if (isSample) 'SAMPLE DETAILS FOR TESTING. DO NOT TRANSFER.',
  ].join('\n');
}

/// Sample details until the studio provides its real ones.
const studioPayment = StudioPaymentDetails(
  accountName: 'Blackbox Studio',
  bank: 'Maybank',
  accountNumber: '5123 4567 8901',
  isSample: true,
);
