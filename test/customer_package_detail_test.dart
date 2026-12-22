import 'dart:convert';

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
}
