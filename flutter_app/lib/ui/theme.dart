import 'package:material_ui/material_ui.dart';

abstract final class DiaryTheme {
  static const background = Color(0xFFFFF9F0);
  static const ink = Color(0xFF5C4A2A);
  static const accent = Color(0xFFF5A623);
  static const muted = Color(0xFF8A7964);
  static Color scoreColor(int score) => score >= 80
      ? const Color(0xFF4CAF82)
      : score >= 50
      ? accent
      : const Color(0xFFE8736B);
  static const border = Color(0xFFE9DDCC);
  static ThemeData get light => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.light,
      primary: const Color(0xFF9B5E00),
      surface: background,
      onSurface: ink,
    ),
    scaffoldBackgroundColor: background,
    appBarTheme: const AppBarTheme(
      backgroundColor: background,
      foregroundColor: ink,
      centerTitle: true,
      elevation: 0,
    ),
    textTheme: const TextTheme(
      bodyLarge: TextStyle(color: ink, height: 1.7),
      bodyMedium: TextStyle(color: ink, height: 1.6),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: ink,
        minimumSize: const Size(48, 52),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: Color(0xFFFFE6B6),
    ),
  );
}
