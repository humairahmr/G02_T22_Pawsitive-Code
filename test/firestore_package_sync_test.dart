import 'package:pbs_pawsitivecode/core/state/firestore_package_sync.dart';
import 'package:pbs_pawsitivecode/features/admin/models/studio_package.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

StudioPackage _pkg(
  String id, {
  List<Uint8List> photos = const [],
  bool visible = true,
}) => StudioPackage(
  id: id,
  name: 'Package $id',
  category: PackageCategory.maternity,
  price: 650,
  durationHours: 1.5,
  description: 'desc',
  included: const ['40 edited photos'],
  photos: photos,
  visible: visible,
);

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  late FakeFirebaseFirestore db;
  late PackageStore store;
  late ValueNotifier<bool> admin;
  late FirestorePackageSync sync;

  setUp(() {
    db = FakeFirebaseFirestore();
    store = PackageStore([_pkg('local-1'), _pkg('local-2')]);
    admin = ValueNotifier(false);
    sync = FirestorePackageSync(
      store: store,
      firestore: db,
      isAdmin: () => admin.value,
      authChanges: admin,
    );
  });

  tearDown(() => sync.dispose());

  test(
    'customer sees packages from Firestore, not the built-in ones',
    () async {
      await db.collection('packages').doc('fs-1').set({
        'name': 'From Firestore',
        'category': 'graduation',
        'price': 450,
        'durationHours': 1,
        'description': 'd',
        'included': ['x'],
        'visible': true,
        'photoCount': 0,
      });
      sync.start();
      await _settle();
      expect(store.packages.map((p) => p.id), ['fs-1']);
      expect(store.packages.single.category, PackageCategory.graduation);
      expect(store.packages.single.price, 450.0);
    },
  );

  test(
    'admin seeds an empty collection with the built-in packages once',
    () async {
      sync.start();
      await _settle();
      expect(
        store.packages,
        isEmpty,
        reason: 'customer view of an empty catalogue',
      );

      admin.value = true; // admin signs in
      await _settle();
      final docs = await db.collection('packages').get();
      expect(docs.docs.map((d) => d.id), containsAll(['local-1', 'local-2']));
      expect(store.packages.length, 2);
    },
  );

  test(
    'admin edits are saved to Firestore, photos in their own documents',
    () async {
      admin.value = true;
      await db
          .collection('packages')
          .doc('p1')
          .set(packageToFirestore(_pkg('p1'))..remove('updatedAt'));
      sync.start();
      await _settle();

      final photo = Uint8List.fromList(List.filled(2000, 7));
      store.update(_pkg('p1', photos: [photo]).copyWith(price: 999));
      await _settle();

      final doc = await db.collection('packages').doc('p1').get();
      expect(doc.data()!['price'], 999);
      expect(doc.data()!['photoCount'], 1);
      final photos = await db.collection('packages/p1/photos').get();
      expect(photos.docs.length, 1);

      // Removing the photo deletes its document.
      store.update(store.byId('p1')!.copyWith(photos: const []));
      await _settle();
      expect((await db.collection('packages/p1/photos').get()).docs, isEmpty);
    },
  );

  test(
    'photos come back when the package is loaded on another phone',
    () async {
      final photo = Uint8List.fromList(List.filled(1500, 3));
      admin.value = true;
      sync.start();
      await _settle();
      store.add(_pkg('new', photos: [photo]));
      await _settle();

      final otherPhone = PackageStore(const []);
      final otherSync = FirestorePackageSync(
        store: otherPhone,
        firestore: db,
        isAdmin: () => false,
      )..start();
      await _settle();
      expect(otherPhone.byId('new')!.photos.single, photo);
      await otherSync.dispose();
    },
  );

  test('hiding a package updates Firestore', () async {
    admin.value = true;
    sync.start();
    await _settle(); // seeds local-1 and local-2
    await _settle();
    store.setVisible('local-1', false);
    await _settle();
    final doc = await db.collection('packages').doc('local-1').get();
    expect(doc.data()!['visible'], false);
  });

  test('a photo over the size limit is refused with a clear error', () async {
    admin.value = true;
    sync.start();
    await _settle();
    final huge = Uint8List(FirestorePackageSync.maxPhotoBytes + 1);
    store.add(_pkg('big', photos: [huge]));
    await _settle();
    expect(sync.lastError.value.toString(), contains('too large'));
  });
}
