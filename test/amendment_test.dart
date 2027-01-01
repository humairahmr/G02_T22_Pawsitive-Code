import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/features/booking_amendment.dart';

void main() {
  test('studio clock handles local and explicit offsets', () {
    expect(sessionInstant('2030-01-08T10:00:00'), DateTime.utc(2030, 1, 8, 2));
    expect(sessionInstant('2030-01-08T02:00:00Z'), DateTime.utc(2030, 1, 8, 2));
  });
  for (final mode in ['eligible', 'late', 'pending', 'admin', 'rejected']) {
    testWidgets('amendment $mode', (tester) async {
      final calls = <Details>[];
      final date = DateTime.now().toUtc().add(
        Duration(days: mode == 'late' ? 5 : 10),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AmendmentPanel(
                admin: mode == 'admin',
                send: (data) async {
                  calls.add(data);
                },
                data: {
                  'session': {
                    'when': date.toIso8601String(),
                    'location': 'Miri',
                  },
                  if (!['late', 'eligible'].contains(mode))
                    'amendment': {
                      'id': 'A',
                      'status': mode == 'rejected' ? 'rejected' : 'pending',
                      'changes': {'location': 'Kuching'},
                      'original': {'location': 'Miri'},
                      'reason': 'Moving',
                      'decision': 'Too far',
                    },
                },
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      if (mode == 'eligible') {
        await tap('Request Changes');
        await tap('Submit request');
        expect(find.text('Enter a reason'), findsOneWidget);
        expect(calls, isEmpty);
      } else if (mode == 'late') {
        expect(find.text('Request Changes'), findsNothing);
        expect(find.textContaining('Contact the studio'), findsOneWidget);
      } else if (mode == 'admin') {
        expect(find.textContaining('Requested: Kuching'), findsOneWidget);
        await tap('Reject');
        await tap('Reject');
        expect(calls, isEmpty);
        await tester.enterText(find.byType(TextFormField), 'Too far');
        await tap('Reject');
        expect(calls.single['reason'], 'Too far');
      } else if (mode == 'pending') {
        expect(find.text('Request Changes'), findsNothing);
        await tap('Withdraw request');
        await tap('Withdraw');
        expect(calls.single['action'], 'withdraw');
      } else {
        expect(find.textContaining('Too far'), findsOneWidget);
      }
    });
  }
}
