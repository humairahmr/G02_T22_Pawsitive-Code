import 'dart:async';

import 'package:flutter/foundation.dart';

/// Topic the `onBookingCreated` Cloud Function sends new bookings to.
const adminBookingsTopic = 'admin-bookings';

/// The parts of Firebase Cloud Messaging the app uses, so the rules below
/// can be tested without a phone.
abstract interface class PushClient {
  /// Asks to show notifications. False if the person said no.
  Future<bool> requestPermission();
  Future<String?> getToken();
  Stream<String> get onTokenRefresh;
  Future<void> subscribeToTopic(String topic);
  Future<void> unsubscribeFromTopic(String topic);

  /// Invalidates this device's token, so nothing sent to it arrives.
  Future<void> deleteToken();
}

/// Where a signed-in person's device token is kept (`users/{uid}.fcmToken`,
/// read by the `onBookingUpdated` Cloud Function).
abstract interface class PushTokenStore {
  Future<void> save(String uid, String token);

  /// Removes [token] from [uid], unless another device has replaced it.
  Future<void> clear(String uid, String token);
}

enum PushAudience { admin, customer }

/// Registers this device for the right notifications for whoever is signed
/// in, and removes the registration when they sign out or switch accounts.
///
/// - Admins get the [adminBookingsTopic] (new booking requests).
/// - Customers get their payment results through their saved token.
/// - Nothing is registered if notifications are turned off.
///
/// Notification problems never block signing in: every failure is logged
/// and skipped.
class PushRegistration {
  PushRegistration({required this.client, required this.store});

  final PushClient client;
  final PushTokenStore store;

  String? _uid;
  PushAudience? _audience;
  String? _token;
  bool _permissionDenied = false;
  StreamSubscription<String>? _refreshSub;
  Future<void> _queue = Future.value();

  /// The account this device is registered for, if any.
  String? get registeredUid => _token == null ? null : _uid;
  String? get token => _token;
  bool get permissionDenied => _permissionDenied;
  bool get receivesAdminBookings =>
      _token != null && _audience == PushAudience.admin;

  /// Runs one change at a time, so quick sign-in/sign-out can't interleave.
  Future<void> _serial(Future<void> Function() step) {
    final next = _queue.then((_) => step()).catchError((Object e) {
      debugPrint('Push notifications: $e');
    });
    _queue = next;
    return next;
  }

  Future<void> register(String uid, PushAudience audience) => _serial(() async {
    // Already set up for this account: don't register twice.
    if (_uid == uid && _audience == audience && _token != null) return;
    if (_uid != null && (_uid != uid || _audience != audience)) {
      await _unregister();
    }
    _uid = uid;
    _audience = audience;

    _permissionDenied = !await client.requestPermission();
    if (_permissionDenied) return;

    final token = await client.getToken();
    if (token == null || token.isEmpty) return;
    await _apply(token);

    _refreshSub ??= client.onTokenRefresh.listen(
      (fresh) => _serial(() async {
        if (_uid != null && _token != null && fresh != _token) {
          await _apply(fresh);
        }
      }),
    );
  });

  Future<void> _apply(String token) async {
    final uid = _uid!;
    await store.save(uid, token);
    if (_audience == PushAudience.admin) {
      await client.subscribeToTopic(adminBookingsTopic);
    } else {
      // A customer on a phone an admin used before must not get admin alerts.
      await client.unsubscribeFromTopic(adminBookingsTopic);
    }
    _token = token;
  }

  /// Call while still signed in (so the saved token can be removed), and
  /// again after sign-out; the second call does nothing.
  Future<void> unregister() => _serial(_unregister);

  Future<void> _unregister() async {
    final uid = _uid;
    final token = _token;
    final audience = _audience;
    _uid = null;
    _audience = null;
    _token = null;
    if (uid == null) return;
    if (audience == PushAudience.admin) {
      await _tryStep(() => client.unsubscribeFromTopic(adminBookingsTopic));
    }
    if (token != null) {
      await _tryStep(() => store.clear(uid, token));
      // Even if the saved copy couldn't be removed, a deleted token can't
      // receive anything, so the next person on this phone is safe.
      await _tryStep(client.deleteToken);
    }
  }

  Future<void> _tryStep(Future<void> Function() step) async {
    try {
      await step();
    } catch (e) {
      debugPrint('Push notifications cleanup: $e');
    }
  }

  Future<void> dispose() async {
    await _refreshSub?.cancel();
    _refreshSub = null;
  }
}

/// Where tapping a notification about [bookingRef] should open.
String? bookingRouteFor(String? bookingRef, {required bool isAdmin}) {
  if (bookingRef == null || bookingRef.isEmpty) return null;
  final ref = Uri.encodeComponent(bookingRef);
  return isAdmin ? '/admin/bookings/$ref' : '/customer/bookings/$ref';
}
