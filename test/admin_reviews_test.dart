import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_reviews_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';

void main() {
  late FakeFirebaseFirestore db;

  setUp(() async {
    db = FakeFirebaseFirestore();
    await db.collection('reviews').doc('BK-1').set({
      'bookingRef': 'BK-1',
      'rating': 5,
      'review': 'Lovely photos',
      'createdAt': Timestamp.fromDate(DateTime(2026, 12, 20)),
    });
    await db.collection('reviews').doc('BK-2').set({
      'bookingRef': 'BK-2',
      'rating': 2,
      'review': '',
      'createdAt': Timestamp.fromDate(DateTime(2026, 12, 21)),
    });
    // Not a valid rating, so it is left out.
    await db.collection('reviews').doc('BK-3').set({
      'bookingRef': 'BK-3',
      'rating': 9,
      'createdAt': Timestamp.fromDate(DateTime(2026, 12, 22)),
    });
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AdminReviewsScreen(firestore: db)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows real reviews and their average', (tester) async {
    await pump(tester);

    expect(find.text('3.5'), findsOneWidget);
    expect(find.text('2 reviews'), findsOneWidget);
    expect(find.text('"Lovely photos"'), findsOneWidget);
    expect(find.text('No written feedback.'), findsOneWidget);
    expect(find.text('Photoshoot - 20 December 2026'), findsOneWidget);
  });

  testWidgets('saves a reply to Firestore', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Reply').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Thank you!');
    await tester.tap(find.text('Send reply'));
    await tester.pumpAndSettle();

    final doc = await db.collection('reviews').doc('BK-2').get();
    expect(doc.data()!['adminReply'], 'Thank you!');
    expect(doc.data()!['repliedAt'], isNotNull);
    expect(find.text('Your reply: Thank you!'), findsOneWidget);
  });

  testWidgets('saves public profile visibility to Firestore', (tester) async {
    await pump(tester);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();

    final doc = await db.collection('reviews').doc('BK-2').get();
    expect(doc.data()!['isPublic'], isFalse);
  });

  test('summary groups ratings by package category', () {
    const base = AdminReview(
      id: 'a',
      customerName: 'A',
      category: PackageCategory.wedding,
      session: 'Wedding',
      date: null,
      rating: 4,
      review: '',
      isPublic: true,
    );
    final summary = ReviewSummary.from([
      base,
      const AdminReview(
        id: 'b',
        customerName: 'B',
        category: PackageCategory.wedding,
        session: 'Wedding',
        date: null,
        rating: 5,
        review: '',
        isPublic: true,
      ),
      const AdminReview(
        id: 'c',
        customerName: 'C',
        category: null,
        session: 'Old package',
        date: null,
        rating: 3,
        review: '',
        isPublic: true,
      ),
    ]);

    expect(summary.count, 3);
    expect(summary.average, 4.0);
    expect(summary.byCategory, {PackageCategory.wedding: 4.5});
    expect(ReviewSummary.from(const []).average, isNull);
  });
}
