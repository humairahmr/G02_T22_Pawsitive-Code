import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/state/save_tracker.dart';

enum PackageCategory { wedding, maternity, preWed, graduation }

extension PackageCategoryLabel on PackageCategory {
  String get label {
    switch (this) {
      case PackageCategory.wedding:
        return 'Wedding';
      case PackageCategory.maternity:
        return 'Maternity';
      case PackageCategory.preWed:
        return 'Pre-Wed';
      case PackageCategory.graduation:
        return 'Graduation';
    }
  }
}

String formatHours(double hours) =>
    hours == hours.roundToDouble() ? '${hours.round()}' : '$hours';

@immutable
class StudioPackage {
  const StudioPackage({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    required this.durationHours,
    required this.description,
    required this.included,
    this.photos = const [],
    required this.visible,
  });

  final String id;
  final String name;
  final PackageCategory category;
  final double price;
  final double durationHours;
  final String description;
  final List<String> included;
  final List<Uint8List> photos;
  final bool visible;

  Duration get bookingDuration =>
      Duration(minutes: (durationHours * 60).round().clamp(30, 480));

  StudioPackage copyWith({
    String? name,
    PackageCategory? category,
    double? price,
    double? durationHours,
    String? description,
    List<String>? included,
    List<Uint8List>? photos,
    bool? visible,
  }) {
    return StudioPackage(
      id: id,
      name: name ?? this.name,
      category: category ?? this.category,
      price: price ?? this.price,
      durationHours: durationHours ?? this.durationHours,
      description: description ?? this.description,
      included: included ?? this.included,
      photos: photos ?? this.photos,
      visible: visible ?? this.visible,
    );
  }
}

const samplePackages = <StudioPackage>[
  StudioPackage(
    id: 'wedding-classic',
    name: 'Wedding Classic',
    category: PackageCategory.wedding,
    price: 1200,
    durationHours: 2,
    description:
        'A timeless wedding package covering your ceremony, couple '
        'portraits and family moments.',
    included: [
      '2 hours of coverage',
      '80 edited photos',
      'Online gallery for 6 months',
    ],
    visible: true,
  ),
  StudioPackage(
    id: 'maternity-glow',
    name: 'Maternity Glow',
    category: PackageCategory.maternity,
    price: 650,
    durationHours: 1.5,
    description: 'A soft, natural maternity session in studio or outdoors.',
    included: ['1.5 hours of coverage', '40 edited photos'],
    visible: true,
  ),
  StudioPackage(
    id: 'pre-wed-story',
    name: 'Pre-Wed Story',
    category: PackageCategory.preWed,
    price: 900,
    durationHours: 2,
    description: 'Tell your story together before the big day.',
    included: ['2 hours of coverage', '60 edited photos'],
    visible: true,
  ),
  StudioPackage(
    id: 'graduation-day',
    name: 'Graduation Day',
    category: PackageCategory.graduation,
    price: 450,
    durationHours: 1,
    description: 'Capture your convocation day.',
    included: ['1 hour of coverage', '30 edited photos'],
    visible: false,
  ),
];

/// Holds packages in memory. When Firebase is running,
/// `FirestorePackageSync` keeps this list in step with Firestore.
class PackageStore extends ChangeNotifier {
  PackageStore([List<StudioPackage>? initial])
    : _packages = List.of(initial ?? samplePackages);

  final List<StudioPackage> _packages;

  /// Called after the admin adds or edits a package, with the version before
  /// the change (null when it is new). Used to save the change to Firestore.
  FutureOr<void> Function(StudioPackage? before, StudioPackage after)? onSaved;

  /// Called after the admin deletes a package.
  void Function(String id)? onDeleted;

  final SaveTracker _saves = SaveTracker();

  /// Completes when the server has confirmed the latest change to package
  /// [id], and throws if that save failed.
  Future<void> whenSaved(String id) => _saves.whenSaved(id);

  void _save(StudioPackage? before, StudioPackage after) {
    final onSaved = this.onSaved;
    if (onSaved == null) {
      _saves.clear(after.id);
      return;
    }
    _saves.track(
      after.id,
      () => onSaved(before, after),
      onFailed: () => _undo(before, after),
    );
  }

  /// Puts a package back the way the server still has it after a failed save,
  /// unless it has been changed again since.
  void _undo(StudioPackage? before, StudioPackage after) {
    final i = _packages.indexWhere((p) => identical(p, after));
    if (i == -1) return;
    if (before == null) {
      _packages.removeAt(i);
    } else {
      _packages[i] = before;
    }
    notifyListeners();
  }

  List<StudioPackage> get packages => List.unmodifiable(_packages);

  StudioPackage? byId(String id) {
    for (final p in _packages) {
      if (p.id == id) return p;
    }
    return null;
  }

  String nextId() => 'pkg-${DateTime.now().microsecondsSinceEpoch}';

  void add(StudioPackage package) {
    _packages.add(package);
    notifyListeners();
    _save(null, package);
  }

  void update(StudioPackage package) {
    final i = _packages.indexWhere((p) => p.id == package.id);
    if (i == -1) return;
    final before = _packages[i];
    _packages[i] = package;
    notifyListeners();
    _save(before, package);
  }

  void setVisible(String id, bool visible) {
    final p = byId(id);
    if (p != null) update(p.copyWith(visible: visible));
  }

  void delete(String id) {
    _packages.removeWhere((p) => p.id == id);
    notifyListeners();
    onDeleted?.call(id);
  }

  /// Replaces the whole list, for example with what Firestore sent.
  /// Does not call [onSaved] or [onDeleted].
  void replaceAll(List<StudioPackage> packages) {
    _packages
      ..clear()
      ..addAll(packages);
    notifyListeners();
  }
}

final packageStore = PackageStore();
