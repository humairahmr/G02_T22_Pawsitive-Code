import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../auth/auth_state.dart';
import 'push_registration.dart';

/// Push notifications work on Android and iOS. Web and Windows skip them.
bool get pushSupported =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Uses FCM registration tokens, which the Cloud Functions send to. The
/// newer installation-ID API (`register`/`onRegistered`) is off by default
/// on Android and iOS and would switch tokens off, so the token calls stay.
class FirebasePushClient implements PushClient {
  FirebasePushClient(this._messaging);
  final FirebaseMessaging _messaging;

  @override
  Future<bool> requestPermission() async {
    final settings = await _messaging.requestPermission();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  // ignore: deprecated_member_use
  Future<String?> getToken() => _messaging.getToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;

  @override
  Future<void> subscribeToTopic(String topic) =>
      _messaging.subscribeToTopic(topic);

  @override
  Future<void> unsubscribeFromTopic(String topic) =>
      _messaging.unsubscribeFromTopic(topic);

  @override
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _messaging.deleteToken();
}

class FirestorePushTokenStore implements PushTokenStore {
  FirestorePushTokenStore(this._db);
  final FirebaseFirestore _db;

  @override
  Future<void> save(String uid, String token) =>
      _db.collection('users').doc(uid).set({
        'fcmToken': token,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  @override
  Future<void> clear(String uid, String token) async {
    final doc = _db.collection('users').doc(uid);
    final snap = await doc.get();
    if (snap.data()?['fcmToken'] != token) return;
    await doc.update({
      'fcmToken': FieldValue.delete(),
      'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
    });
  }
}

/// Keeps this device's notification registration in step with sign-in,
/// shows notifications that arrive while the app is open, and opens the
/// booking when one is tapped.
void startPushNotifications({
  required AuthState auth,
  required GoRouter router,
  required GlobalKey<ScaffoldMessengerState> messenger,
}) {
  if (!pushSupported) return;
  final messaging = FirebaseMessaging.instance;
  final registration = PushRegistration(
    client: FirebasePushClient(messaging),
    store: FirestorePushTokenStore(FirebaseFirestore.instance),
  );

  // Remove the saved token while still signed in, then sign out.
  auth.beforeSignOut = registration.unregister;

  void sync() {
    final uid = auth.uid;
    if (auth.isSignedIn && uid != null) {
      registration.register(
        uid,
        auth.isAdmin ? PushAudience.admin : PushAudience.customer,
      );
    } else {
      registration.unregister();
    }
  }

  auth.addListener(sync);
  sync();

  void openBooking(RemoteMessage message) {
    final route = bookingRouteFor(
      message.data['bookingRef'] as String?,
      isAdmin: auth.isAdmin,
    );
    if (route != null && auth.isSignedIn) router.push(route);
  }

  // Android doesn't show notifications while the app is open, so show it
  // in the app instead (once, not as a second system notification).
  FirebaseMessaging.onMessage.listen((message) {
    final text = message.notification?.body;
    if (text == null) return;
    messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text(text),
        action: message.data['bookingRef'] == null
            ? null
            : SnackBarAction(
                label: 'View',
                onPressed: () => openBooking(message),
              ),
      ),
    );
  });
  FirebaseMessaging.onMessageOpenedApp.listen(openBooking);
  unawaited(
    messaging.getInitialMessage().then((m) {
      if (m != null) openBooking(m);
    }),
  );
}
