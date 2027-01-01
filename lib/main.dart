import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/state/studio_repository.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';

import 'core/notifications/firebase_push.dart';
import 'core/state/firestore_booking_sync.dart';
import 'core/state/firestore_package_sync.dart';
import 'core/state/firestore_studio_config_sync.dart';
import 'features/admin/admin_offers_screen.dart';
import 'features/admin/admin_social_media_screen.dart';
import 'features/admin/admin_working_hours_screen.dart';

import 'firebase_options.dart';

/// Debug token registered in Firebase console > App Check > Manage debug
/// tokens. Passed with --dart-define so it never goes into the repo.
const _appCheckDebugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');

/// App Check proves requests come from this app, so nobody else can use the
/// studio's Gemini quota. Release builds use Play Integrity; debug builds use
/// a debug token.
Future<void> _startAppCheck() async {
  if (Firebase.apps.isEmpty || kIsWeb) return;
  // Debug builds without a registered token skip App Check. This only
  // works while App Check for AI Logic is in "Monitoring" mode.
  if (!kReleaseMode && _appCheckDebugToken.isEmpty) return;
  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kReleaseMode
          ? const AndroidPlayIntegrityProvider()
          : AndroidDebugProvider(
              debugToken: _appCheckDebugToken.isEmpty
                  ? null
                  : _appCheckDebugToken,
            ),
    );
  } catch (e) {
    debugPrint('App Check not started: $e');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase initialization skipped: $e');
  }
  await _startAppCheck();
  await studioRepository.load();
  _startFirestoreSync();
  if (Firebase.apps.isNotEmpty) {
    startPushNotifications(
      auth: authState,
      router: appRouter,
      messenger: appMessengerKey,
    );
  }
  runApp(const BlackboxStudioApp());
}

/// Connects the app's data to Firestore. Skipped when Firebase didn't start
/// (for example in tests), so the app still works from local data.
void _startFirestoreSync() {
  if (Firebase.apps.isEmpty) return;
  FirestorePackageSync(
    store: studioRepository.packages,
    firestore: FirebaseFirestore.instance,
    isAdmin: () => authState.isAdmin,
    authChanges: authState,
  ).start();
  FirestoreBookingSync(
    repository: studioRepository,
    firestore: FirebaseFirestore.instance,
    currentUid: () => authState.uid,
    isAdmin: () => authState.isAdmin,
    authChanges: authState,
  ).start();
  FirestoreStudioConfigSync(
    firestore: FirebaseFirestore.instance,
    offers: OfferStore.instance,
    socialLinks: SocialLinkStore.instance,
    workingHours: WorkingHoursStore.instance,
    contact: ContactBinding(
      read: () => studioRepository.studioContact,
      write: studioRepository.updateStudioContact,
      changes: studioRepository,
    ),
    isAdmin: () => authState.isAdmin,
    authChanges: authState,
  ).start();
}

/// Lets notifications that arrive while the app is open show a message.
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();

class BlackboxStudioApp extends StatelessWidget {
  const BlackboxStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      scaffoldMessengerKey: appMessengerKey,
      title: 'Blackbox Studio',
      theme: AppTheme.dark,
      routerConfig: appRouter,
    );
  }
}
