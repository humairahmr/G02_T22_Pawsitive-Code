import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/state/studio_repository.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';

import 'package:firebase_core/firebase_core.dart';

import 'features/auth/admin_auth_screen.dart' show demoEnabled;
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kDebugMode && const bool.fromEnvironment('ADMIN_DEMO', defaultValue: true)) {
    demoEnabled = true;
    runApp(const BlackboxStudioApp());
    return;
  }
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (e) {
    debugPrint('Firebase initialization skipped: $e');
  }
  await studioRepository.load();
  runApp(const BlackboxStudioApp());
}

class BlackboxStudioApp extends StatelessWidget {
  const BlackboxStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Blackbox Studio',
      theme: AppTheme.dark,
      routerConfig: appRouter,
    );
  }
}
