import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'features/auth/admin_auth_screen.dart';
import 'main.dart' as app;

// Preview the seeded UI without initializing cloud services or local storage.
void main() {
  if (!kDebugMode) {
    throw UnsupportedError('Use lib/main.dart for non-debug builds.');
  }
  demoEnabled = true;
  runApp(const app.BlackboxStudioApp());
}
