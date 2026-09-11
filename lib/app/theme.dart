import 'package:flutter/material.dart';

class AppTheme {
  // FeedTrack color palette
  static const Color blackForest = Color(0xFF00441B);
  static const Color darkTeal = Color(0xFF003333);
  static const Color seaGreen = Color(0xFF238B45);
  static const Color yellowGreen = Color(0xFF99CC33);
  static const Color platinum = Color(0xFFF3F4F6);
  static const Color white = Color(0xFFFFFFFF);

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
      backgroundColor: white,
      foregroundColor: blackForest,
      elevation: 0,
      centerTitle: false,
    ),

    cardTheme: CardThemeData(
      color: white,
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(16),
        ),
      ),
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: white,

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
        borderSide: const BorderSide(
          color: seaGreen,
          width: 1.5,
        ),
      ),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: seaGreen,
        foregroundColor: white,
        minimumSize: const Size(
          double.infinity,
          52,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: seaGreen,
      ),
    ),
  );
}