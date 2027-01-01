import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/features/customer/account_deletion.dart';

void main() {
  for (final scenario in [
    'blocked',
    'wrong password',
    'cancel',
    'deleted',
    'pending',
    'offline',
  ]) {
    testWidgets('Account closure $scenario', (tester) async {
      int calls = 0;
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showDialog<String>(
                    context: context,
                    builder: (_) => AccountDeletionDialog(
                      check: () async => scenario == 'blocked'
                          ? 'Review booking ABC'
                          : 'eligible',
                      verify: (value) async {
                        expect(value, 'secret');
                        if (scenario == 'wrong password') {
                          throw StateError('invalid');
                        }
                      },
                      delete: () async {
                        calls++;
                        if (scenario == 'offline') throw StateError('offline');
                        return scenario;
                      },
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('Open');
      await tap('Check bookings');
      if (scenario == 'blocked') {
        expect(find.text('Review booking ABC'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        await tap('Back to profile');
      } else {
        await tester.enterText(find.byType(TextField), 'secret');
        await tap('Verify password');
        expect(calls, 0);
        if (scenario == 'wrong password') {
          expect(find.textContaining('Verification failed'), findsOneWidget);
        } else if (scenario == 'cancel') {
          await tap('Cancel');
        } else {
          await tap('Delete permanently');
          expect(calls, 1);
          if (scenario == 'offline') {
            expect(find.textContaining('status unknown'), findsOneWidget);
          } else {
            expect(result, scenario);
          }
          return;
        }
      }
      expect(calls, 0);
      expect(result, isNull);
    });
  }
}
