import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../features/admin/admin_offers_screen.dart';
import '../../features/admin/admin_social_media_screen.dart';
import '../../features/admin/admin_working_hours_screen.dart';
import 'studio_repositories.dart';

/// Keeps offers and studio settings in step with Firestore.
///
/// Firestore layout:
/// ```
/// offers/{id}               one document per offer
/// studioConfig/schedule     days (Mon..Sun opening hours), blockedDays
/// studioConfig/social       links (Instagram, Facebook, ...)
/// studioConfig/contact      studioName, phone, email, whatsapp
/// ```
/// Everyone receives live updates. Only the admin's changes are written back
/// (the security rules allow nothing else). The first time an admin opens the
/// app while a setting is missing in Firestore, the app's current value is
/// uploaded, so the studio doesn't start empty.
class FirestoreStudioConfigSync {
  FirestoreStudioConfigSync({
    required FirebaseFirestore firestore,
    required this.offers,
    required this.socialLinks,
    required this.workingHours,
    required this.contact,
    required this.isAdmin,
    this.authChanges,
  }) : _db = firestore;

  final FirebaseFirestore _db;
  final OfferStore offers;
  final SocialLinkStore socialLinks;
  final WorkingHoursStore workingHours;
  final ContactBinding contact;

  /// Whether the signed-in user is the studio admin.
  final bool Function() isAdmin;

  /// Notifies when someone signs in or out.
  final Listenable? authChanges;

  /// The last error from reading or saving.
  final ValueNotifier<Object?> lastError = ValueNotifier<Object?>(null);

  final List<StreamSubscription<Object?>> _subs = [];
  final List<VoidCallback> _stopListening = [];

  /// True while a change from Firestore is being applied, so it isn't
  /// written straight back.
  bool _applyingRemote = false;

  // Offers
  Set<String> _remoteOfferIds = {};
  bool _offersMissing = false;
  List<StudioOffer> _offerSeed = const [];

  // Settings documents that don't exist yet in Firestore.
  final Set<String> _missingDocs = {};

  DocumentReference<Map<String, dynamic>> _config(String id) =>
      _db.collection('studioConfig').doc(id);

  void start() {
    if (_subs.isNotEmpty) return;
    _offerSeed = offers.all;

    _listen(offers, _pushOffers);
    _listen(socialLinks, () => _pushDoc('social'));
    _listen(workingHours, () => _pushDoc('schedule'));
    _listen(contact, () => _pushDoc('contact'));
    if (authChanges != null) _listen(authChanges!, _seedMissing);

    _subs.add(
      _db.collection('offers').snapshots().listen(_onOffers, onError: _onError),
    );
    for (final id in const ['schedule', 'social', 'contact']) {
      _subs.add(
        _config(id).snapshots().listen((s) => _onDoc(id, s), onError: _onError),
      );
    }
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    for (final stop in _stopListening) {
      stop();
    }
    _stopListening.clear();
  }

  void _listen(Listenable source, VoidCallback onChange) {
    void listener() {
      if (_applyingRemote) return;
      onChange();
    }

    source.addListener(listener);
    _stopListening.add(() => source.removeListener(listener));
  }

  void _applyRemote(VoidCallback apply) {
    _applyingRemote = true;
    try {
      apply();
    } finally {
      _applyingRemote = false;
    }
  }

  void _onError(Object error) {
    lastError.value = error;
    debugPrint('Studio settings sync failed: $error');
  }

  // ------------------------------------------------------------------ offers

  void _onOffers(QuerySnapshot<Map<String, dynamic>> snap) {
    if (snap.docs.isEmpty && snap.metadata.isFromCache) return;
    _remoteOfferIds = {for (final d in snap.docs) d.id};
    if (snap.docs.isEmpty) {
      _offersMissing = true;
      _seedMissing();
      if (!isAdmin()) _applyRemote(() => offers.replaceAll(const []));
      return;
    }
    _offersMissing = false;
    final list = [
      for (final d in snap.docs)
        StudioOffer.fromJson({...d.data(), 'id': d.id}),
    ]..sort((a, b) => b.launches.compareTo(a.launches));
    _applyRemote(() => offers.replaceAll(list));
  }

  Future<void> _pushOffers() async {
    if (!isAdmin()) return;
    try {
      final batch = _db.batch();
      final current = offers.all;
      for (final o in current) {
        batch.set(_db.collection('offers').doc(o.id), o.toJson()..remove('id'));
      }
      final currentIds = {for (final o in current) o.id};
      for (final id in _remoteOfferIds.difference(currentIds)) {
        batch.delete(_db.collection('offers').doc(id));
      }
      await batch.commit();
      lastError.value = null;
    } catch (error) {
      _onError(error);
    }
  }

  // ---------------------------------------------------------- settings docs

  Map<String, Object?> _docData(String id) => switch (id) {
    'schedule' => {
      'days': [for (final d in workingHours.days) d.toJson()],
      'blockedDays': [for (final d in workingHours.blockedDates) _dateKey(d)]
        ..sort(),
    },
    'social' => {
      'links': [for (final l in socialLinks.links) l.toJson()],
    },
    'contact' => contactToFirestore(contact.value),
    _ => throw ArgumentError(id),
  };

  void _onDoc(String id, DocumentSnapshot<Map<String, dynamic>> snap) {
    final data = snap.data();
    if (data == null) {
      if (snap.metadata.isFromCache) return;
      _missingDocs.add(id);
      _seedMissing();
      return;
    }
    _missingDocs.remove(id);
    try {
      _applyRemote(() {
        switch (id) {
          case 'schedule':
            final days = [
              for (final d in (data['days'] as List? ?? const []))
                if (d is Map) DaySchedule.fromJson(d.cast<String, Object?>()),
            ];
            final blocked = {
              for (final d in (data['blockedDays'] as List? ?? const []))
                if (d is String && DateTime.tryParse(d) != null)
                  DateTime.parse(d),
            };
            if (days.length == 7) {
              workingHours.replaceAll(days, blocked);
            }
          case 'social':
            socialLinks.replaceAll([
              for (final l in (data['links'] as List? ?? const []))
                if (l is Map) SocialLink.fromJson(l.cast<String, Object?>()),
            ]);
          case 'contact':
            contact.value = contactFromFirestore(data, contact.value);
        }
      });
    } catch (error) {
      _onError(error);
    }
  }

  Future<void> _pushDoc(String id) async {
    if (!isAdmin()) return;
    try {
      await _config(id).set(_docData(id));
      lastError.value = null;
    } catch (error) {
      _onError(error);
    }
  }

  /// Uploads whatever is missing in Firestore when an admin is signed in.
  void _seedMissing() {
    if (!isAdmin()) return;
    for (final id in _missingDocs.toList()) {
      _missingDocs.remove(id);
      unawaited(_pushDoc(id));
    }
    if (_offersMissing && _offerSeed.isNotEmpty) {
      _offersMissing = false;
      _applyRemote(() => offers.replaceAll(_offerSeed));
      unawaited(_pushOffers());
    }
  }

  static String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// Lets the sync read and change the studio contact details, which live
/// inside `StudioRepository` rather than in a store of their own.
class ContactBinding extends ChangeNotifier {
  ContactBinding({
    required this.read,
    required this.write,
    required Listenable changes,
  }) {
    _last = read();
    changes.addListener(_onRepositoryChanged);
  }

  /// Reads the current contact details.
  final StudioContactDetails Function() read;

  /// Saves new contact details in the app.
  final void Function(StudioContactDetails) write;
  late StudioContactDetails _last;

  StudioContactDetails get value => read();

  set value(StudioContactDetails details) {
    _last = details;
    write(details);
  }

  // The repository notifies for every kind of change; only pass on the ones
  // where the contact details actually changed.
  void _onRepositoryChanged() {
    final now = read();
    if (_sameContact(now, _last)) return;
    _last = now;
    notifyListeners();
  }

  static bool _sameContact(StudioContactDetails a, StudioContactDetails b) =>
      a.studioName == b.studioName &&
      a.phone == b.phone &&
      a.email == b.email &&
      a.whatsapp == b.whatsapp;
}

@visibleForTesting
Map<String, Object?> contactToFirestore(StudioContactDetails c) => {
  'studioName': c.studioName,
  'phone': c.phone,
  'email': c.email,
  'whatsapp': c.whatsapp,
};

@visibleForTesting
StudioContactDetails contactFromFirestore(
  Map<String, dynamic> data,
  StudioContactDetails fallback,
) => StudioContactDetails(
  studioName: data['studioName'] as String? ?? fallback.studioName,
  phone: data['phone'] as String? ?? fallback.phone,
  email: data['email'] as String? ?? fallback.email,
  whatsapp: data['whatsapp'] as String? ?? fallback.whatsapp,
);
