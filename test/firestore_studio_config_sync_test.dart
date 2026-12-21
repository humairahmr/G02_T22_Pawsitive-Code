import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/state/firestore_studio_config_sync.dart';
import 'package:pbs_pawsitivecode/core/state/studio_repositories.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_offers_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_social_media_screen.dart';
import 'package:pbs_pawsitivecode/features/admin/admin_working_hours_screen.dart';

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

const _defaultContact = StudioContactDetails(
  studioName: 'Blackbox Studio',
  phone: '+60 12-345 6789',
  email: 'studio@blackbox.my',
  whatsapp: '+60 12-345 6789',
);

/// Stands in for StudioRepository's contact details.
class _FakeRepo extends ChangeNotifier {
  StudioContactDetails contact = _defaultContact;
  void update(StudioContactDetails c) {
    contact = c;
    notifyListeners();
  }
}

void main() {
  late FakeFirebaseFirestore db;
  late ValueNotifier<bool> admin;
  late _FakeRepo repo;
  late FirestoreStudioConfigSync sync;

  // The stores are app-wide singletons, so remember their starting state.
  final initialOffers = OfferStore.instance.all.toList();
  final initialLinks = [
    for (final l in SocialLinkStore.instance.links)
      SocialLink.fromJson(l.toJson()),
  ];
  final initialDays = [
    for (final d in WorkingHoursStore.instance.days)
      DaySchedule.fromJson(d.toJson()),
  ];

  setUp(() {
    OfferStore.instance.replaceAll(initialOffers);
    SocialLinkStore.instance.replaceAll([
      for (final l in initialLinks) SocialLink.fromJson(l.toJson()),
    ]);
    WorkingHoursStore.instance.replaceAll([
      for (final d in initialDays) DaySchedule.fromJson(d.toJson()),
    ], {});
    db = FakeFirebaseFirestore();
    admin = ValueNotifier(false);
    repo = _FakeRepo();
    sync = FirestoreStudioConfigSync(
      firestore: db,
      offers: OfferStore.instance,
      socialLinks: SocialLinkStore.instance,
      workingHours: WorkingHoursStore.instance,
      contact: ContactBinding(
        read: () => repo.contact,
        write: repo.update,
        changes: repo,
      ),
      isAdmin: () => admin.value,
      authChanges: admin,
    );
  });

  tearDown(() => sync.dispose());

  test(
    'admin sign-in uploads offers and settings when Firestore is empty',
    () async {
      sync.start();
      await _settle();
      expect(OfferStore.instance.all, isEmpty, reason: 'customer view');
      expect((await db.collection('offers').get()).docs, isEmpty);

      admin.value = true;
      await _settle();
      final offers = await db.collection('offers').get();
      expect(offers.docs.length, initialOffers.length);
      expect(OfferStore.instance.all.length, initialOffers.length);
      for (final id in ['schedule', 'social', 'contact']) {
        final doc = await db.collection('studioConfig').doc(id).get();
        expect(doc.exists, isTrue, reason: id);
      }
    },
  );

  test('customer receives offers and settings from Firestore', () async {
    await db
        .collection('offers')
        .doc('xmas')
        .set(
          StudioOffer(
            id: 'xmas',
            name: 'Christmas',
            discountType: DiscountType.percent,
            discountValue: 15,
            appliesTo: 'All packages',
            launches: DateTime(2026, 12, 20),
            closes: DateTime(2026, 12, 27),
          ).toJson()..remove('id'),
        );
    await db.collection('studioConfig').doc('contact').set({
      'studioName': 'Blackbox',
      'phone': '+60 11-111 1111',
      'email': 'hello@blackbox.my',
      'whatsapp': '+60 11-111 1111',
    });
    await db.collection('studioConfig').doc('social').set({
      'links': [
        {'id': 'ig', 'app': 'Instagram', 'handle': '@bb', 'isPublic': true},
      ],
    });
    sync.start();
    await _settle();

    expect(OfferStore.instance.all.single.name, 'Christmas');
    expect(repo.contact.phone, '+60 11-111 1111');
    expect(SocialLinkStore.instance.links.single.handle, '@bb');
  });

  test('admin changes are saved, and a removed offer is deleted', () async {
    admin.value = true;
    sync.start();
    await _settle();

    SocialLinkStore.instance.update('sl1', handle: '@blackbox.studio');
    repo.update(repo.contact.copyWith(phone: '+60 19-999 9999'));
    final removed = OfferStore.instance.all.first.id;
    OfferStore.instance.remove(removed);
    await _settle();

    final social = await db.collection('studioConfig').doc('social').get();
    expect(
      (social.data()!['links'] as List).first['handle'],
      '@blackbox.studio',
    );
    final contact = await db.collection('studioConfig').doc('contact').get();
    expect(contact.data()!['phone'], '+60 19-999 9999');
    final offer = await db.collection('offers').doc(removed).get();
    expect(offer.exists, isFalse);
  });

  test('working hours and blocked days round-trip through Firestore', () async {
    admin.value = true;
    sync.start();
    await _settle();

    final days = [
      for (final d in WorkingHoursStore.instance.days)
        DaySchedule.fromJson(d.toJson()),
    ];
    days[6] = DaySchedule(
      slots: [TimeSlot(start: '10:00 AM', end: '01:00 PM')],
    ); // open on Sunday
    WorkingHoursStore.instance.update(days, {DateTime(2026, 12, 25)});
    await _settle();

    final doc = await db.collection('studioConfig').doc('schedule').get();
    expect(doc.data()!['blockedDays'], ['2026-12-25']);
    expect((doc.data()!['days'] as List)[6]['closed'], false);

    // Another phone loads the same schedule.
    WorkingHoursStore.instance.replaceAll(initialDays, {});
    await db.collection('studioConfig').doc('schedule').update({
      'blockedDays': ['2026-12-25', '2026-12-26'],
    });
    await _settle();
    expect(WorkingHoursStore.instance.blockedDates, {
      DateTime(2026, 12, 25),
      DateTime(2026, 12, 26),
    });
  });

  test('customers never write to Firestore', () async {
    sync.start();
    await _settle();
    SocialLinkStore.instance.update('sl1', handle: '@hacker');
    repo.update(repo.contact.copyWith(phone: '000'));
    await _settle();
    final social = await db.collection('studioConfig').doc('social').get();
    expect(social.exists, isFalse);
  });
}
