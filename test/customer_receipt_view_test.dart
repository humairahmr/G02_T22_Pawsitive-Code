import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';
import 'package:pbs_pawsitivecode/features/admin/models/payment_review.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_booking_result_screen.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_widgets.dart';
import 'package:pbs_pawsitivecode/features/customer/models/my_booking.dart';
import 'package:pbs_pawsitivecode/core/state/firestore_studio_sync.dart';
import 'package:pdfx/pdfx.dart';

void main() {
  test('receipt type detection handles extensionless Firebase URLs', () {
    final extensionlessPdf = Uint8List.fromList(
      'unused prefix %PDF-1.4'.codeUnits,
    );
    expect(
      detectCustomerReceiptType(
        extensionlessPdf,
        fileName: 'https://firebasestorage.googleapis.com/v0/b/example/o/receipt?alt=media',
      ),
      'pdf',
    );
    expect(
      detectCustomerReceiptType(
        Uint8List.fromList([0x00]),
        contentType: 'application/pdf',
      ),
      'pdf',
    );
    expect(
      detectCustomerReceiptType(
        Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        fileName: 'receipt.pdf',
      ),
      'png',
    );
  });

  test('receipt Storage references can be reconstructed after reopening', () {
    expect(
      FirestoreStudioSync.receiptStoragePath(
        customerUid: 'customer-uid',
        bookingRef: 'BBS-261201-010',
        stage: PaymentStage.deposit,
        extension: 'pdf',
      ),
      'receipts/customer-uid/BBS-261201-010/deposit.pdf',
    );
  });

  testWidgets('receipt upload accepts only the stated receipt formats', (
    tester,
  ) async {
    const acceptedFormats =
        'Accepted payment receipt formats: PDF, PNG and JPG/JPEG.';

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReceiptUploadBox(
            fileName: null,
            onPick: _noop,
            onRemove: _noop,
          ),
        ),
      ),
    );
    expect(find.text(acceptedFormats), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReceiptUploadBox(
            fileName: 'receipt.pdf',
            onPick: _noop,
            onRemove: _noop,
          ),
        ),
      ),
    );
    expect(find.text(acceptedFormats), findsOneWidget);
  });

  testWidgets('booking details opens the uploaded receipt image', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ref = 'BBS-261201-001';
    final receiptBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l2kAAAAASUVORK5CYII=',
    );
    final payments = BookingStore([
      AdminBooking(
        ref: ref,
        customerName: 'Customer',
        packageName: 'Portrait Session',
        total: 200,
        dateLabel: '1 Dec 2026',
        sortKey: 1,
        dueKey: 20261124,
        balanceDue: '24 Nov',
        deposit: PaymentReview(
          bookingRef: ref,
          customerName: 'Customer',
          email: 'customer@example.com',
          method: PaymentMethod.qrCode,
          amount: 100,
          status: PaymentStatus.pendingVerification,
          receiptUploadedAt: DateTime(2026, 11, 29, 12),
          receiptFileName: 'receipt.png',
          receiptBytes: receiptBytes,
        ),
        balance: PaymentReview(
          bookingRef: ref,
          customerName: 'Customer',
          email: 'customer@example.com',
          method: PaymentMethod.cash,
          stage: PaymentStage.balance,
          amount: 100,
          status: PaymentStatus.unpaid,
        ),
      ),
    ]);
    final store = MyBookingStore(
      payments: payments,
      initial: [MyBooking(ref: ref, when: DateTime(2026, 12, 1, 10))],
    );
    addTearDown(store.dispose);
    addTearDown(payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingDetailScreen(bookingRef: ref, store: store),
      ),
    );
    final listScrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(ListView).first,
        matching: find.byType(Scrollable),
      ),
    );
    listScrollable.position.jumpTo(listScrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();

    expect(find.text('receipt.png'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
  });

  testWidgets('booking details renders a valid JPEG receipt as an image', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final booking = _booking(
      ref: 'BBS-261201-007',
      depositStatus: PaymentStatus.pendingVerification,
      balanceStatus: PaymentStatus.unpaid,
      receiptBytes: base64Decode(
        '/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAABAAEDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD8qqKKKAP/2Q==',
      ),
      receiptFileName: 'receipt.jpeg',
    );
    final store = _storeFor(booking);
    addTearDown(store.dispose);
    addTearDown(store.payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingDetailScreen(
          bookingRef: booking.ref,
          store: store,
        ),
      ),
    );
    await tester.ensureVisible(find.text('View uploaded receipt'));
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(
      find.text('This image receipt is corrupted or could not be displayed.'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('receipt stored only in Firebase can be reopened from details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final booking = _booking(
      ref: 'BBS-261201-009',
      depositStatus: PaymentStatus.pendingVerification,
      balanceStatus: PaymentStatus.unpaid,
      receiptFileName: 'receipt',
      receiptStoragePath: 'https://firebasestorage.googleapis.com/v0/b/example/o/receipt?alt=media',
    );
    final store = _storeFor(booking);
    addTearDown(store.dispose);
    addTearDown(store.payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingDetailScreen(
          bookingRef: booking.ref,
          store: store,
        ),
      ),
    );
    await tester.ensureVisible(find.text('View uploaded receipt'));
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Could not retrieve this receipt. It may be unavailable or you may be offline.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('PDF receipt uses a PDF viewer and handles invalid documents', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final booking = _booking(
      ref: 'BBS-261201-004',
      depositStatus: PaymentStatus.pendingVerification,
      balanceStatus: PaymentStatus.unpaid,
      receiptBytes: Uint8List.fromList('%PDF-1.7'.codeUnits),
      receiptFileName: 'receipt.pdf',
    );
    final store = _storeFor(booking);
    addTearDown(store.dispose);
    addTearDown(store.payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingDetailScreen(
          bookingRef: booking.ref,
          store: store,
          receiptPdfDocumentLoader: (_) =>
              Future<PdfDocument>.error(const FormatException('invalid PDF')),
        ),
      ),
    );
    await tester.ensureVisible(find.text('View uploaded receipt'));
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();

    expect(find.byType(PdfView), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(
      find.text('This PDF receipt is corrupted or could not be opened.'),
      findsOneWidget,
    );
  });

  testWidgets('booking result reopens a PDF receipt without image decoding', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final booking = _booking(
      ref: 'BBS-261201-008',
      depositStatus: PaymentStatus.pendingVerification,
      balanceStatus: PaymentStatus.unpaid,
      receiptBytes: Uint8List.fromList('%PDF-1.4'.codeUnits),
      receiptFileName: 'receipt.pdf',
    );
    final store = _storeFor(booking);
    addTearDown(store.dispose);
    addTearDown(store.payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingResultScreen(
          bookingRef: booking.ref,
          store: store,
          receiptPdfDocumentLoader: (_) async => _EmptyPdfDocument(),
        ),
      ),
    );
    await tester.ensureVisible(find.text('View uploaded receipt'));
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();

    expect(find.byType(PdfView), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(
      find.byKey(const Key('pdfx.root.success.test-receipt')),
      findsOneWidget,
    );
  });

  testWidgets('corrupted image receipt shows a friendly preview error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final booking = _booking(
      ref: 'BBS-261201-005',
      depositStatus: PaymentStatus.pendingVerification,
      balanceStatus: PaymentStatus.unpaid,
      receiptBytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x00]),
      receiptFileName: 'receipt.jpg',
    );
    final store = _storeFor(booking);
    addTearDown(store.dispose);
    addTearDown(store.payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingDetailScreen(
          bookingRef: booking.ref,
          store: store,
        ),
      ),
    );
    await tester.ensureVisible(find.text('View uploaded receipt'));
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();

    expect(
      find.text('This image receipt is corrupted or could not be displayed.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('unsupported existing receipt shows a friendly error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final booking = _booking(
      ref: 'BBS-261201-006',
      depositStatus: PaymentStatus.pendingVerification,
      balanceStatus: PaymentStatus.unpaid,
      receiptBytes: Uint8List.fromList([0x4D, 0x5A, 0x00]),
      receiptFileName: 'receipt.exe',
    );
    final store = _storeFor(booking);
    addTearDown(store.dispose);
    addTearDown(store.payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingDetailScreen(
          bookingRef: booking.ref,
          store: store,
        ),
      ),
    );
    await tester.ensureVisible(find.text('View uploaded receipt'));
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();

    expect(
      find.text('This receipt is corrupted or in an unsupported format.'),
      findsOneWidget,
    );
  });

  testWidgets('approved QR deposit shows paid status and preserves receipt', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final booking = _booking(
      ref: 'BBS-261201-002',
      depositStatus: PaymentStatus.paid,
      balanceStatus: PaymentStatus.unpaid,
      receiptBytes: _receiptBytes,
      receiptFileName: 'approved.png',
    );
    final store = _storeFor(booking);
    addTearDown(store.dispose);
    addTearDown(store.payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingResultScreen(
          bookingRef: booking.ref,
          store: store,
        ),
      ),
    );

    expect(find.text('Payment due'), findsOneWidget);
    expect(find.text('Deposit'), findsOneWidget);
    expect(find.text('QR Code'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.textContaining('remaining balance'), findsOneWidget);
    expect(find.textContaining('in person'), findsNothing);

    await tester.ensureVisible(find.text('View uploaded receipt'));
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();
    expect(find.text('approved.png'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingDetailScreen(
          bookingRef: booking.ref,
          store: store,
        ),
      ),
    );
    expect(find.text('Balance'), findsOneWidget);
    await tester.ensureVisible(find.text('View deposit receipt'));
    await tester.tap(find.text('View deposit receipt'));
    await tester.pumpAndSettle();
    expect(find.text('approved.png'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('fully paid promotion keeps its QR payment in My Bookings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final booking = _booking(
      ref: 'BBS-261201-003',
      depositStatus: PaymentStatus.paid,
      balanceStatus: PaymentStatus.paid,
      fullPayment: true,
      receiptBytes: _receiptBytes,
      receiptFileName: 'promo-receipt.png',
    );
    expect(customerPayment(booking), same(booking.deposit));
    final store = _storeFor(booking);
    addTearDown(store.dispose);
    addTearDown(store.payments.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingResultScreen(
          bookingRef: booking.ref,
          store: store,
        ),
      ),
    );

    expect(find.text('Booking confirmed'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('QR Code'), findsOneWidget);
    expect(find.textContaining('fully paid'), findsOneWidget);
    expect(find.textContaining('RM 0'), findsNothing);
    await tester.ensureVisible(find.text('View uploaded receipt'));
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();
    expect(find.text('promo-receipt.png'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      MaterialApp(
        home: CustomerBookingDetailScreen(
          bookingRef: booking.ref,
          store: store,
        ),
      ),
    );
    expect(find.text('QR Code'), findsOneWidget);
    expect(find.text('Cash'), findsNothing);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.textContaining('RM 0'), findsNothing);
    await tester.ensureVisible(find.text('View uploaded receipt'));
    await tester.tap(find.text('View uploaded receipt'));
    await tester.pumpAndSettle();
    expect(find.text('promo-receipt.png'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });
}

void _noop() {}

final _receiptBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l2kAAAAASUVORK5CYII=',
);

AdminBooking _booking({
  required String ref,
  required PaymentStatus depositStatus,
  required PaymentStatus balanceStatus,
  bool fullPayment = false,
  Uint8List? receiptBytes,
  String? receiptFileName,
  String? receiptStoragePath,
}) => AdminBooking(
  ref: ref,
  customerName: 'Customer',
  packageName: 'Portrait Session',
  total: 200,
  dateLabel: '1 Dec 2026',
  sortKey: 1,
  dueKey: 20261124,
  balanceDue: '24 Nov',
  requiresFullPayment: fullPayment,
  deposit: PaymentReview(
    bookingRef: ref,
    customerName: 'Customer',
    email: 'customer@example.com',
    method: PaymentMethod.qrCode,
    amount: fullPayment ? 200 : 100,
    status: depositStatus,
    receiptFileName: receiptFileName,
    receiptBytes: receiptBytes,
    receiptStoragePath: receiptStoragePath,
  ),
  balance: PaymentReview(
    bookingRef: ref,
    customerName: 'Customer',
    email: 'customer@example.com',
    method: PaymentMethod.cash,
    stage: PaymentStage.balance,
    amount: fullPayment ? 0 : 100,
    status: balanceStatus,
  ),
);

MyBookingStore _storeFor(AdminBooking booking) {
  final payments = BookingStore([booking]);
  return MyBookingStore(
    payments: payments,
    initial: [MyBooking(ref: booking.ref, when: DateTime(2026, 12, 1, 10))],
  );
}

class _EmptyPdfDocument extends PdfDocument {
  _EmptyPdfDocument()
    : super(sourceName: 'test', id: 'test-receipt', pagesCount: 0);

  @override
  Future<void> close() async {}

  @override
  Future<PdfPage> getPage(
    int pageNumber, {
    bool autoCloseAndroid = false,
  }) async => throw StateError('Empty test document has no pages.');

  @override
  bool operator ==(Object other) => identical(this, other);

  @override
  int get hashCode => identityHashCode(this);
}
