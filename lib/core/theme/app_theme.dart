import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../theme/design_tokens.dart';

abstract final class AppTheme {
  static ThemeData get dark {
    GoogleFonts.config.allowRuntimeFetching = false;
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: DesignTokens.studioYellow,
          brightness: Brightness.dark,
        ).copyWith(
          primary: DesignTokens.studioYellow,
          onPrimary: DesignTokens.background,
          secondary: DesignTokens.studioYellow,
          surface: DesignTokens.darkSurface,
          onSurface: Colors.white,
        );
    final baseTheme = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFF1A1A1A),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF1A1A1A),
        foregroundColor: Colors.white,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
        ),
      ),
    );
    final baseTextTheme = baseTheme.textTheme;
    final headerTextTheme = GoogleFonts.frauncesTextTheme(baseTextTheme);
    final bodyTextTheme = GoogleFonts.ptSansTextTheme(baseTextTheme);
    final textTheme = baseTextTheme.copyWith(
      displayLarge: headerTextTheme.displayLarge?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 32,
      ),
      displayMedium: headerTextTheme.displayMedium?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 32,
      ),
      displaySmall: headerTextTheme.displaySmall?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 32,
      ),
      headlineLarge: headerTextTheme.headlineLarge?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 32,
      ),
      headlineMedium: headerTextTheme.headlineMedium?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 24,
      ),
      headlineSmall: headerTextTheme.headlineSmall?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 24,
      ),
      titleLarge: bodyTextTheme.titleLarge?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w600,
        fontSize: 20,
      ),
      titleMedium: bodyTextTheme.titleMedium?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w600,
        fontSize: 20,
      ),
      titleSmall: bodyTextTheme.titleSmall?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w600,
        fontSize: 14,
      ),
      bodyLarge: bodyTextTheme.bodyLarge?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w400,
        fontSize: 16,
      ),
      bodyMedium: bodyTextTheme.bodyMedium?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w400,
        fontSize: 14,
      ),
      bodySmall: bodyTextTheme.bodySmall?.copyWith(
        color: Colors.white70,
        fontWeight: FontWeight.w400,
        fontSize: 12,
      ),
      labelLarge: bodyTextTheme.labelLarge?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w600,
        fontSize: 14,
      ),
      labelMedium: bodyTextTheme.labelMedium?.copyWith(
        color: Colors.white70,
        fontWeight: FontWeight.w400,
        fontSize: 12,
      ),
      labelSmall: bodyTextTheme.labelSmall?.copyWith(
        color: Colors.white70,
        fontWeight: FontWeight.w400,
        fontSize: 12,
      ),
    );

    return baseTheme.copyWith(
      textTheme: textTheme,
      dialogTheme: DialogThemeData(
        titleTextStyle: textTheme.titleLarge,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: DesignTokens.darkSurface,
        indicatorColor: DesignTokens.studioYellow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return textTheme.labelMedium!.copyWith(
            color: states.contains(WidgetState.selected)
                ? DesignTokens.studioYellow
                : Colors.white70,
            fontSize: 12,
          );
        }),
      ),
    );
  }
}
