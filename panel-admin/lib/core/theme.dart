import 'package:flutter/material.dart';

/// Colores del panel: oscuro, con el naranja de MotoVerse como acento.
class PColors {
  static const bg = Color(0xFF0F1115);
  static const sidebar = Color(0xFF14171D);
  static const card = Color(0xFF1A1E25);
  static const cardHover = Color(0xFF20252E);
  static const border = Color(0xFF2A2F39);
  static const text = Color(0xFFF2F4F7);
  static const textSecondary = Color(0xFFA3AAB8);
  static const textMuted = Color(0xFF6B7280);
  static const accent = Color(0xFFFF7A2F);
  static const blue = Color(0xFF3FA9F5);
  static const green = Color(0xFF3CCB7F);
  static const purple = Color(0xFFB57BFF);
  static const yellow = Color(0xFFFFC93C);
  static const red = Color(0xFFFF5C5C);
}

ThemeData panelTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    fontFamily: 'Segoe UI',
    colorScheme: const ColorScheme.dark(
      primary: PColors.accent,
      secondary: PColors.blue,
      surface: PColors.card,
      error: PColors.red,
    ),
    scaffoldBackgroundColor: PColors.bg,
  );
  return base.copyWith(
    dividerColor: PColors.border,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: PColors.bg,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: PColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: PColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: PColors.accent),
      ),
      labelStyle: const TextStyle(color: PColors.textSecondary),
      helperMaxLines: 3,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: PColors.accent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: PColors.text,
        side: const BorderSide(color: PColors.border),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: PColors.card),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: PColors.cardHover,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: PColors.border),
      ),
      textStyle: const TextStyle(color: PColors.text, fontSize: 12),
    ),
  );
}

const h1 = TextStyle(
  fontSize: 24,
  fontWeight: FontWeight.w700,
  color: PColors.text,
);
const h2 = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w600,
  color: PColors.text,
);
const muted = TextStyle(fontSize: 13, color: PColors.textSecondary);
