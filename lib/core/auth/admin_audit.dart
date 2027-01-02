import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../features/admin/models/payment_review.dart';
import '../domain/studio_rules.dart';
import 'auth_state.dart';

/// Keep a stable staff identifier without copying a personal email or name
/// into a customer-readable document.
String? get currentAdminUid {
  final uid = authState.isAdmin ? authState.uid : null;
  if (Firebase.apps.isNotEmpty &&
      (uid == null ||
          uid.isEmpty ||
          FirebaseAuth.instance.currentUser?.uid != uid)) {
    return null;
  }
  return uid;
}

String staffLabel(String? uid) => uid != null
    ? 'Admin · $uid'
    : Firebase.apps.isEmpty
    ? 'Offline staff'
    : 'Sign in again';

BookingHistoryEntry auditEntry({
  required DateTime timestamp,
  required String action,
  String? actor,
  PaymentStatus? fromStatus,
  PaymentStatus? toStatus,
  String? note,
}) {
  // Explicit actors are used for customer cancellations and system expiry.
  final uid = actor == null ? currentAdminUid : null;
  if (actor == null && uid == null && Firebase.apps.isNotEmpty) {
    throw const DomainRuleException('Sign in again as an administrator.');
  }
  return BookingHistoryEntry(
    timestamp: timestamp.toUtc(),
    actor: actor ?? staffLabel(uid),
    actorUid: uid,
    action: action,
    fromStatus: fromStatus,
    toStatus: toStatus,
    note: note,
  );
}
