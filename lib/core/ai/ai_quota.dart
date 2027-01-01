import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

/// Limits how often one customer can ask Gemini for suggestions, so the
/// studio stays inside the free Gemini tier (SRS NFR-AI-03: at most 50
/// requests per user per day).
///
/// * Daily: at most [dailyLimit] requests per Malaysia calendar day, counted
///   in `aiUsage/{uid}` in Firestore. The security rules check every
///   increase, so the limit holds across reinstalls and other phones.
///   Request 50 is allowed; request 51 is refused until the next day.
/// * Per minute: at most [perMinuteLimit] requests in any 60 seconds on
///   this phone, so a burst of taps can't use up the day at once.
class AiQuota {
  AiQuota({
    required FirebaseFirestore firestore,
    required this.uid,
    DateTime Function()? clock,
    this.dailyLimit = 50,
    this.perMinuteLimit = 10,
  }) : _db = firestore,
       _clock = clock ?? DateTime.now;

  final FirebaseFirestore _db;
  final DateTime Function() _clock;

  /// The signed-in customer, or null when nobody is signed in.
  final String? uid;

  final int dailyLimit;
  final int perMinuteLimit;

  final List<DateTime> _recent = [];

  /// Malaysia is UTC+8 all year (no daylight saving).
  static const _malaysiaOffset = Duration(hours: 8);

  /// The Malaysia calendar day as a number of days since 1 January 1970.
  /// The Firestore rules work this out the same way from the server time.
  static int malaysiaDay(DateTime time) =>
      (time.toUtc().add(_malaysiaOffset).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay);

  /// Uses one request if the customer has any left. Returns why not, or
  /// null when the request may go ahead.
  Future<AiQuotaRefusal?> tryUse() async {
    final id = uid;
    if (id == null) return AiQuotaRefusal.signedOut;
    final now = _clock();
    _recent.removeWhere((t) => now.difference(t) >= const Duration(minutes: 1));
    if (_recent.length >= perMinuteLimit) return AiQuotaRefusal.perMinute;

    final today = malaysiaDay(now);
    final doc = _db.collection('aiUsage').doc(id);
    final allowed = await _db.runTransaction<bool>((tx) async {
      final data = (await tx.get(doc)).data();
      final sameDay = data?['day'] == today;
      final used = sameDay ? (data?['count'] as num? ?? 0).toInt() : 0;
      if (used >= dailyLimit) return false;
      tx.set(doc, {
        'day': today,
        'count': used + 1,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return true;
    });
    if (!allowed) return AiQuotaRefusal.daily;
    _recent.add(now);
    return null;
  }
}

enum AiQuotaRefusal {
  signedOut('Sign in to get AI suggestions.'),
  perMinute('Too many AI requests in a minute. Please wait a moment.'),
  daily("You've used today's AI suggestions. Try again tomorrow.");

  const AiQuotaRefusal(this.message);

  /// Shown to the customer above the nearest open days.
  final String message;
}

final _quotas = <String, AiQuota>{};

/// The quota for this customer, kept for as long as the app runs so the
/// per-minute count survives leaving and reopening the booking screen.
/// Null when Firebase isn't running (tests, offline start) or nobody is
/// signed in.
AiQuota? aiQuotaFor(String? uid) {
  if (uid == null || Firebase.apps.isEmpty) return null;
  return _quotas.putIfAbsent(
    uid,
    () => AiQuota(firestore: FirebaseFirestore.instance, uid: uid),
  );
}
