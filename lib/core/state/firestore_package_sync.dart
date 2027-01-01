import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../features/admin/models/studio_package.dart';

/// Keeps [PackageStore] in step with the `packages` collection in Firestore.
///
/// * Everyone (signed in or not) receives live updates, so a change the admin
///   makes shows up on every customer's phone.
/// * When the admin adds or edits a package, the change is written to
///   Firestore. The security rules only let admins do that.
/// * The first time an admin opens the app while the collection is still
///   empty, the packages already in the app are uploaded once, so the studio
///   does not start with an empty catalogue.
///
/// Firestore layout:
/// ```
/// packages/{id}                 name, category, price, durationHours,
///                               description, included, visible,
///                               photoCount, photosVersion, updatedAt
/// packages/{id}/photos/{index}  data (bytes), index
/// ```
/// Photos live in their own documents because one Firestore document can hold
/// at most 1 MB, and a package can have up to three photos.
class FirestorePackageSync {
  FirestorePackageSync({
    required this.store,
    required FirebaseFirestore firestore,
    required this.isAdmin,
    this.authChanges,
  }) : _db = firestore;

  /// Largest photo that fits in one Firestore document, with room to spare.
  static const maxPhotoBytes = 1000 * 1000;

  final PackageStore store;
  final FirebaseFirestore _db;

  /// Whether the signed-in user is the studio admin.
  final bool Function() isAdmin;

  /// Notifies when someone signs in or out, so an admin who signs in later
  /// can still upload the first packages.
  final Listenable? authChanges;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  final Map<String, _CachedPhotos> _photoCache = {};
  bool _collectionIsEmpty = false;
  bool _seeding = false;
  List<StudioPackage> _seedSource = const [];
  int _snapshotGeneration = 0;

  /// The last error from reading or saving, for showing or debugging.
  final ValueNotifier<Object?> lastError = ValueNotifier<Object?>(null);

  CollectionReference<Map<String, dynamic>> get _packages =>
      _db.collection('packages');

  void start() {
    if (_sub != null) return;
    // What the app shows before Firestore answers; uploaded if the admin
    // finds the collection empty.
    _seedSource = store.packages;
    store.onSaved = _save;
    store.onDeleted = (id) => unawaited(_delete(id));
    authChanges?.addListener(_maybeSeed);
    _sub = _packages.snapshots().listen(
      _onSnapshot,
      onError: (Object error) {
        lastError.value = error;
        debugPrint('Package sync failed to read: $error');
      },
    );
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    authChanges?.removeListener(_maybeSeed);
    store.onSaved = null;
    store.onDeleted = null;
  }

  // ---------------------------------------------------------------- reading

  Future<void> _onSnapshot(QuerySnapshot<Map<String, dynamic>> snap) async {
    final generation = ++_snapshotGeneration;

    if (snap.docs.isEmpty) {
      // An empty answer from the phone's offline cache only means "nothing
      // downloaded yet", so keep what the app already shows.
      if (snap.metadata.isFromCache) return;
      _collectionIsEmpty = true;
      _maybeSeed();
      if (!isAdmin()) store.replaceAll(const []);
      return;
    }
    _collectionIsEmpty = false;

    final packages = <StudioPackage>[];
    for (final doc in snap.docs) {
      try {
        final data = doc.data();
        final photos = await _photosFor(doc.id, data);
        packages.add(packageFromFirestore(doc.id, data, photos));
      } catch (error) {
        // Skip a broken package instead of hiding the whole catalogue.
        debugPrint('Skipping package ${doc.id}: $error');
      }
    }
    // A newer snapshot arrived while photos were downloading: let it win.
    if (generation != _snapshotGeneration) return;
    packages.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    store.replaceAll(packages);
    lastError.value = null;
  }

  Future<List<Uint8List>> _photosFor(
    String id,
    Map<String, dynamic> data,
  ) async {
    final count = (data['photoCount'] as num?)?.toInt() ?? 0;
    final version = (data['photosVersion'] as num?)?.toInt() ?? 0;
    if (count == 0) return const [];

    final cached = _photoCache[id];
    if (cached != null && cached.version == version) return cached.photos;

    final snap = await _packages
        .doc(id)
        .collection('photos')
        .orderBy('index')
        .get();
    final photos = [
      for (final doc in snap.docs)
        if (doc.data()['data'] is Blob) (doc.data()['data'] as Blob).bytes,
    ];
    _photoCache[id] = _CachedPhotos(version, photos);
    return photos;
  }

  // ---------------------------------------------------------------- writing

  Future<void> _save(StudioPackage? before, StudioPackage after) async {
    try {
      final photosChanged =
          before == null || !_samePhotos(before.photos, after.photos);
      final batch = _db.batch();
      final doc = _packages.doc(after.id);

      final fields = packageToFirestore(after);
      if (photosChanged) {
        for (final photo in after.photos) {
          if (photo.lengthInBytes > maxPhotoBytes) {
            throw StateError(
              'A photo of "${after.name}" is too large to save '
              '(${photo.lengthInBytes ~/ 1000} KB, limit ${maxPhotoBytes ~/ 1000} KB).',
            );
          }
        }
        final version = DateTime.now().millisecondsSinceEpoch;
        fields['photosVersion'] = version;
        for (var i = 0; i < after.photos.length; i++) {
          batch.set(doc.collection('photos').doc('$i'), {
            'index': i,
            'data': Blob(after.photos[i]),
          });
        }
        // Remove photos that were taken off the package.
        final oldCount = before?.photos.length ?? 3;
        for (var i = after.photos.length; i < oldCount; i++) {
          batch.delete(doc.collection('photos').doc('$i'));
        }
        // Remember them now so our own update doesn't download them again.
        _photoCache[after.id] = _CachedPhotos(version, after.photos);
      }
      batch.set(doc, fields, SetOptions(merge: true));
      await batch.commit();
      lastError.value = null;
    } catch (error) {
      lastError.value = error;
      debugPrint('Could not save package ${after.id}: $error');
      // Let the edit screen know, so it can offer to try again.
      rethrow;
    }
  }

  Future<void> _delete(String id) async {
    try {
      final doc = _packages.doc(id);
      final photos = await doc.collection('photos').get();
      final batch = _db.batch();
      for (final p in photos.docs) {
        batch.delete(p.reference);
      }
      batch.delete(doc);
      await batch.commit();
      _photoCache.remove(id);
    } catch (error) {
      lastError.value = error;
      debugPrint('Could not delete package $id: $error');
    }
  }

  /// Uploads the packages already in the app when an admin finds the
  /// Firestore collection empty. Runs at most once per app start.
  void _maybeSeed() {
    if (!_collectionIsEmpty || _seeding || !isAdmin()) return;
    final local = _seedSource;
    if (local.isEmpty) return;
    _seeding = true;
    _collectionIsEmpty = false;
    for (final p in local) {
      unawaited(_save(null, p));
    }
  }

  static bool _samePhotos(List<Uint8List> a, List<Uint8List> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i]) && !listEquals(a[i], b[i])) return false;
    }
    return true;
  }
}

class _CachedPhotos {
  const _CachedPhotos(this.version, this.photos);
  final int version;
  final List<Uint8List> photos;
}

/// The package fields stored in `packages/{id}` (photos are stored separately).
@visibleForTesting
Map<String, Object?> packageToFirestore(StudioPackage p) => {
  'name': p.name,
  'category': p.category.name,
  'price': p.price,
  'durationHours': p.durationHours,
  'description': p.description,
  'included': p.included,
  'visible': p.visible,
  'photoCount': p.photos.length,
  'updatedAt': FieldValue.serverTimestamp(),
};

/// Builds a [StudioPackage] from a `packages/{id}` document.
@visibleForTesting
StudioPackage packageFromFirestore(
  String id,
  Map<String, dynamic> data,
  List<Uint8List> photos,
) {
  final categoryName = data['category'] as String?;
  return StudioPackage(
    id: id,
    name: data['name'] as String? ?? 'Untitled package',
    category: PackageCategory.values.firstWhere(
      (c) => c.name == categoryName,
      orElse: () => PackageCategory.wedding,
    ),
    price: (data['price'] as num?)?.toDouble() ?? 0,
    durationHours: (data['durationHours'] as num?)?.toDouble() ?? 1,
    description: data['description'] as String? ?? '',
    included: [
      for (final item in (data['included'] as List? ?? const []))
        if (item is String) item,
    ],
    photos: photos,
    visible: data['visible'] as bool? ?? false,
  );
}
