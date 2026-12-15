import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Brand colors for MotoVerse.
class AppColors {
  AppColors._();

  static const Color background = Color(0xFF0F1115);
  static const Color surface = Color(0xFF1A1D23);
  static const Color accent = Color(0xFFFF7A2F);
  static const Color textPrimary = Color(0xFFF3F4F6);
  static const Color textSecondary = Color(0xFFA1A7B3);
  static const Color textMuted = Color(0xFF6B7280);
  static const Color border = Color(0xFF262A32);
  static const Color borderStrong = Color(0xFF2A2E36);
}

/// Builds the app's dark theme.
class AppTheme {
  AppTheme._();

  /// Minimum height for tappable buttons.
  static const double minButtonHeight = 48;

  /// [useGoogleFonts] can be disabled in tests to avoid network font loading.
  static ThemeData dark({bool useGoogleFonts = true}) {
    const colorScheme = ColorScheme.dark(
      primary: AppColors.accent,
      onPrimary: AppColors.background,
      secondary: AppColors.accent,
      onSecondary: AppColors.background,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      onSurfaceVariant: AppColors.textSecondary,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
    );

    final bodyText = base.textTheme.apply(
      bodyColor: AppColors.textPrimary,
      displayColor: AppColors.textPrimary,
    );

    final textTheme = useGoogleFonts ? _applyFonts(bodyText) : bodyText;

    const buttonSize = Size(64, minButtonHeight);

    return base.copyWith(
      textTheme: textTheme,
      cardTheme: const CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.background,
          minimumSize: buttonSize,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: buttonSize),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: buttonSize),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: buttonSize),
      ),
    );
  }

  /// Space Grotesk for headings, Inter for everything else.
  static TextTheme _applyFonts(TextTheme base) {
    final inter = GoogleFonts.interTextTheme(base);
    TextStyle? grotesk(TextStyle? style) =>
        GoogleFonts.spaceGrotesk(textStyle: style, fontWeight: FontWeight.w700);

    return inter.copyWith(
      displayLarge: grotesk(base.displayLarge),
      displayMedium: grotesk(base.displayMedium),
      displaySmall: grotesk(base.displaySmall),
      headlineLarge: grotesk(base.headlineLarge),
      headlineMedium: grotesk(base.headlineMedium),
      headlineSmall: grotesk(base.headlineSmall),
      titleLarge: grotesk(base.titleLarge),
    );
  }
}
