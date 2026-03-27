/// App theme — Clean light mode with vibrant accents.
/// Design language: White backgrounds, pure black text,
/// soft shadows, and electric cyan/blue accents for buttons.
library;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  AppTheme._();

  // ─── Color Palette (Light Mode) ───────────────────────────────
  static const Color primaryLight = Color(0xFFFFFFFF); // Pure white background
  static const Color surfaceLight = Color(0xFFF5F7FA); // Light gray surface
  static const Color cardLight = Color(0xFFFFFFFF);    // White cards
  
  // Keep accents vibrant
  static const Color accentBlue = Color(0xFF00B0FF);
  static const Color accentCyan = Color(0xFF00E5FF);
  static const Color alarmRed = Color(0xFFFF1744);
  static const Color alarmOrange = Color(0xFFFF9100);
  static const Color successGreen = Color(0xFF00E676);
  static const Color warningYellow = Color(0xFFFFEA00);
  
  // Text colors for light mode (dark text)
  static const Color textPrimary = Color(0xFF000000);  // Pure black
  static const Color textSecondary = Color(0xFF455A64); // Dark gray
  static const Color textMuted = Color(0xFF78909C);     // Medium gray

  // Keep dark primary for when we need it (like map controls)
  static const Color primaryDark = Color(0xFF0A0E21);

  // ─── Gradients ────────────────────────────────────────────────
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentBlue, accentCyan],
  );

  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFFFFFFF), Color(0xFFF5F7FA)],
  );

  static const LinearGradient alarmGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [alarmRed, alarmOrange],
  );

  // ─── Theme Data (Light Theme) ─────────────────────────────────
  static ThemeData get lightTheme => ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: primaryLight,
        primaryColor: accentBlue,
        colorScheme: const ColorScheme.light(
          primary: accentBlue,
          secondary: accentCyan,
          surface: surfaceLight,
          error: alarmRed,
          onPrimary: Colors.white,
          onSecondary: Colors.black,
          onSurface: textPrimary,
        ),
        textTheme: GoogleFonts.interTextTheme(
          const TextTheme(
            displayLarge: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.w800,
              color: textPrimary,
              letterSpacing: -1.5,
            ),
            displayMedium: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w700,
              color: textPrimary,
              letterSpacing: -1.0,
            ),
            headlineLarge: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
            headlineMedium: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: textPrimary,
            ),
            titleLarge: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: textPrimary,
            ),
            titleMedium: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: textSecondary,
            ),
            bodyLarge: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w400,
              color: textPrimary,
            ),
            bodyMedium: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              color: textSecondary,
            ),
            labelLarge: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.white, // Buttons have white text normally
              letterSpacing: 0.5,
            ),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          iconTheme: IconThemeData(color: textPrimary),
          titleTextStyle: TextStyle(
            color: textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: accentBlue,
            foregroundColor: Colors.white,
            elevation: 2,
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: surfaceLight,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: accentBlue, width: 2),
          ),
          hintStyle: const TextStyle(color: textMuted),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 18,
          ),
        ),
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: Colors.black,
          selectionColor: Colors.black.withValues(alpha: 0.1),
          selectionHandleColor: Colors.black,
        ),
        iconTheme: const IconThemeData(color: textPrimary),
      );

  // ─── Soft Shadows (Replacement for Glassmorphism) ────────────
  // White themes look better with soft shadows and clean borders
  // instead of the semi-transparent glass effect from dark mode.
  static BoxDecoration get glassDecoration => BoxDecoration(
        color: cardLight,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.grey.shade200,
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 15,
            offset: const Offset(0, 4),
          ),
        ],
      );

  static BoxDecoration glassDecorationWithColor(Color color) => BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: color.withValues(alpha: 0.3),
          width: 1.5,
        ),
      );
}
