import 'package:flutter/material.dart';

class AppTheme {
  // Brand tokens mirror the FeedTrack web theme.
  static const Color blackForest = Color(0xFF004225);
  static const Color darkTeal = Color(0xFF004D40);
  static const Color seaGreen = Color(0xFF2E8B57);
  static const Color yellowGreen = Color(0xFF99CC33);
  static const Color platinum = Color(0xFFF1EDE4);
  static const Color white = Color(0xFFFFFFFF);
  static const Color mutedSurface = Color(0xFFEEF1F2);
  static const double pageInset = 16;
  static const double sectionGap = 24;
  static const double cardGap = 12;
  static const double cardRadius = 16;
  static const double touchTarget = 48;

  static ThemeData lightTheme = ThemeData(
    useMaterial3: true,

    scaffoldBackgroundColor: platinum,

    colorScheme: ColorScheme.fromSeed(
      seedColor: seaGreen,
      primary: seaGreen,
      secondary: yellowGreen,
      surface: white,
    ),

    appBarTheme: const AppBarTheme(
      backgroundColor: blackForest,
      foregroundColor: white,
      elevation: 0,
      centerTitle: false,
    ),

    cardTheme: CardThemeData(
      color: white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(cardRadius)),
      ),
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),

      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),

      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),

      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: seaGreen, width: 1.5),
      ),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: seaGreen,
        foregroundColor: white,
        minimumSize: const Size(0, touchTarget),
        textStyle: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: seaGreen,
        foregroundColor: white,
        minimumSize: const Size(0, touchTarget),
        textStyle: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: darkTeal,
        minimumSize: const Size(48, touchTarget),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: darkTeal,
        minimumSize: const Size(48, touchTarget),
        side: const BorderSide(color: darkTeal),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      elevation: 0,
      type: BottomNavigationBarType.fixed,
      backgroundColor: blackForest,
      selectedItemColor: yellowGreen,
      unselectedItemColor: Colors.white70,
      selectedLabelStyle: TextStyle(fontWeight: FontWeight.w700),
      unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w500),
    ),
  );
}
