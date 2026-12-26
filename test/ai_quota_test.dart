import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pbs_pawsitivecode/core/ai/ai_quota.dart';

void main() {
  late FakeFirebaseFirestore db;
  // 10:00 AM in Malaysia.
  var now = DateTime.utc(2027, 1, 4, 2);

  AiQuota quota({String? uid = 'alice'}) =>
      AiQuota(firestore: db, uid: uid, clock: () => now);

  /// Uses [n] requests, spread out so the per-minute limit never applies
  /// (six time windows, as in the QA check).
  Future<List<AiQuotaRefusal?>> use(AiQuota q, int n) async {
    final results = <AiQuotaRefusal?>[];
    for (var i = 0; i < n; i++) {
      now = now.add(const Duration(minutes: 6));
      results.add(await q.tryUse());
    }
    return results;
  }

  setUp(() {
    db = FakeFirebaseFirestore();
    now = DateTime.utc(2027, 1, 4, 2);
  });

  test('requests 49 and 50 are allowed and request 51 is refused', () async {
    final q = quota();
    final results = await use(q, 51);

    expect(results.take(50), everyElement(isNull));
    expect(results[48], isNull, reason: 'request 49');
    expect(results[49], isNull, reason: 'request 50');
    expect(results[50], AiQuotaRefusal.daily, reason: 'request 51');
    final doc = await db.collection('aiUsage').doc('alice').get();
    expect(doc.data()!['count'], 50);
  });

  test('the limit is per customer and survives a new phone', () async {
    await use(quota(), 50);
    expect(await quota().tryUse(), AiQuotaRefusal.daily);
    expect(await quota(uid: 'bob').tryUse(), isNull);
  });

  test('requests are available again on the next Malaysia day', () async {
    final q = quota();
    // Start at 6:00 PM Malaysia time so the 51 requests end before midnight.
    now = DateTime.utc(2027, 1, 4, 10);
    await use(q, 50);
    expect(await q.tryUse(), AiQuotaRefusal.daily);

    // 11:59 PM in Malaysia is still the same day.
    now = DateTime.utc(2027, 1, 4, 15, 59);
    expect(await q.tryUse(), AiQuotaRefusal.daily);

    // 12:00 AM in Malaysia (4:00 PM UTC) starts a new day.
    now = DateTime.utc(2027, 1, 4, 16);
    expect(await q.tryUse(), isNull);
    final doc = await db.collection('aiUsage').doc('alice').get();
    expect(doc.data()!['count'], 1);
  });

  test('the per-minute limit still works', () async {
    final q = quota();
    for (var i = 0; i < 10; i++) {
      now = now.add(const Duration(seconds: 3));
      expect(await q.tryUse(), isNull);
    }
    expect(await q.tryUse(), AiQuotaRefusal.perMinute);

    now = now.add(const Duration(minutes: 1));
    expect(await q.tryUse(), isNull);
    // Refused requests don't count towards the day.
    final doc = await db.collection('aiUsage').doc('alice').get();
    expect(doc.data()!['count'], 11);
  });

  test('nobody signed in gets no AI requests', () async {
    expect(await quota(uid: null).tryUse(), AiQuotaRefusal.signedOut);
  });

  test('the Malaysia day matches the one the security rules use', () {
    // 2027-01-04 16:00 UTC is midnight on 5 January in Malaysia.
    final midnight = DateTime.utc(2027, 1, 4, 16);
    expect(
      AiQuota.malaysiaDay(midnight),
      AiQuota.malaysiaDay(midnight.subtract(const Duration(seconds: 1))) + 1,
    );
    expect(
      AiQuota.malaysiaDay(midnight),
      (midnight.millisecondsSinceEpoch + 28800000) ~/ 86400000,
    );
  });
}
