import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:pbs_pawsitivecode/features/customer/customer_package_detail_screen.dart';

void main() {
  testWidgets(
    'uploaded thumbnails switch photos and ratings follow this package',
    (tester) async {
      final db = FakeFirebaseFirestore();
      final reviews = db.collection('reviews');
      final photos = List.generate(
        6,
        (_) => base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      );
      final package = StudioPackage(
        id: 'test-gallery',
        name: 'Test',
        category: PackageCategory.wedding,
        price: 120,
        durationHours: 1,
        description: 'Test package',
        included: const [],
        photos: photos,
        visible: true,
      );
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: CustomerPackageDetailScreen(package: package, firestore: db),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No ratings yet'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
      final images = find.byType(Image);
      await tester.tap(images.at(2));
      await tester.pumpAndSettle();
      expect(
        (tester.widget<Image>(images.first).image as MemoryImage).bytes,
        same(photos[1]),
      );
      for (final rating in [4, 5, 9]) {
        await reviews.add({'packageId': package.id, 'rating': rating});
      }
      await reviews.add({'packageId': 'other', 'rating': 1});
      await tester.pumpAndSettle();
      expect(find.text('4.5 (2)'), findsOneWidget);
    },
  );

  testWidgets('shows public written reviews with the studio reply', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    final reviews = db.collection('reviews');
    await reviews.doc('B1').set({
      'packageId': 'p1',
      'rating': 5,
      'review': 'Beautiful photos',
      'adminReply': 'Thank you for coming!',
      'createdAt': Timestamp.fromDate(DateTime(2026, 12, 20)),
    });
    await reviews.doc('B2').set({
      'packageId': 'p1',
      'rating': 2,
      'review': 'Hidden by the studio',
      'isPublic': false,
    });
    await reviews.doc('B3').set({'packageId': 'p1', 'rating': 4});
    final package = StudioPackage(
      id: 'p1',
      name: 'Test',
      category: PackageCategory.wedding,
      price: 120,
      durationHours: 1,
      description: 'Test package',
      included: const [],
      visible: true,
    );
    tester.view.physicalSize = const Size(430, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomerPackageDetailScreen(package: package, firestore: db),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('3.7 (3)'), findsOneWidget);
    expect(find.text('"Beautiful photos"'), findsOneWidget);
    expect(
      find.text('Reply from Blackbox Studio: Thank you for coming!'),
      findsOneWidget,
    );
    expect(find.text('20 December 2026'), findsOneWidget);
    expect(find.textContaining('Hidden by the studio'), findsNothing);
  });
}
