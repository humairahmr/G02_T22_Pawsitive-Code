import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfx/pdfx.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_booking_detail_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/admin_booking.dart';

const receipt =
    '%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>\nendobj\n4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n5 0 obj\n<< /Length 46 >>\nstream\nBT /F1 18 Tf 30 120 Td (Receipt RM 700) Tj ET\nendstream\nendobj\nxref\n0 6\n0000000000 65535 f \n0000000009 00000 n \n0000000058 00000 n \n0000000115 00000 n \n0000000241 00000 n \n0000000311 00000 n \ntrailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n406\n%%EOF\n';

void main() {
  for (final broken in [false, true]) {
    testWidgets(
      'Admin Expand opens ${broken ? "an error for a truncated PDF" : "the PDF viewer"}',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 950));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final booking = sampleAdminBookings.first;
        final data = broken ? receipt.split('%%EOF').first : receipt;
        // Keep native rendering out of widget tests on Linux CI.
        final document = Completer<PdfDocument>();
        final requests = <Uint8List>[];
        final store = BookingStore([
          booking.withPayment(
            booking.deposit.copyWith(
              receiptBytes: Uint8List.fromList(data.codeUnits),
              receiptFileName: 'receipt.pdf',
            ),
          ),
        ]);
        await tester.pumpWidget(
          MaterialApp(
            home: AdminBookingDetailScreen(
              bookingRef: booking.ref,
              store: store,
              pdfLoader: (bytes) {
                requests.add(bytes);
                return document.future;
              },
            ),
          ),
        );
        final expand = find.text('Expand');
        await tester.ensureVisible(expand);
        await tester.tap(expand);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(PdfView), broken ? findsNothing : findsOneWidget);
        if (broken) {
          expect(requests, isEmpty);
          expect(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.text('PDF receipt is broken'),
            ),
            findsOneWidget,
          );
        } else {
          expect(requests.single, orderedEquals(receipt.codeUnits));
        }
      },
    );
  }
}
