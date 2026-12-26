import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pbs_pawsitivecode/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the app theme loads bundled fonts without network access', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    expect(
      manifest.listAssets(),
      containsAll([
        'assets/fonts/Fraunces-Regular.ttf',
        'assets/fonts/Fraunces-Medium.ttf',
        'assets/fonts/PTSans-Regular.ttf',
      ]),
    );

    final theme = AppTheme.dark;
    expect(GoogleFonts.config.allowRuntimeFetching, isFalse);
    await GoogleFonts.pendingFonts();
    expect(theme.textTheme.headlineLarge?.fontFamily, startsWith('Fraunces'));
    expect(theme.textTheme.bodyMedium?.fontFamily, startsWith('PTSans'));
  });
}
