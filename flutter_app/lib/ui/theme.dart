import 'package:material_ui/material_ui.dart';

import '../domain/ui_theme.dart';
import 'theme_catalog.dart';

class DiaryColours extends ThemeExtension<DiaryColours> {
  const DiaryColours({
    required this.card,
    required this.muted,
    required this.border,
    required this.selected,
    required this.accent,
  });
  final Color card, muted, border, selected, accent;
  @override
  DiaryColours copyWith({
    Color? card,
    Color? muted,
    Color? border,
    Color? selected,
    Color? accent,
  }) => DiaryColours(
    card: card ?? this.card,
    muted: muted ?? this.muted,
    border: border ?? this.border,
    selected: selected ?? this.selected,
    accent: accent ?? this.accent,
  );
  @override
  DiaryColours lerp(covariant DiaryColours? other, double t) => other == null
      ? this
      : DiaryColours(
          card: Color.lerp(card, other.card, t)!,
          muted: Color.lerp(muted, other.muted, t)!,
          border: Color.lerp(border, other.border, t)!,
          selected: Color.lerp(selected, other.selected, t)!,
          accent: Color.lerp(accent, other.accent, t)!,
        );
}

abstract final class DiaryTheme {
  static UiThemeKind? effectiveKind(UiThemeKind? requested) =>
      requested?.premium == true ? null : requested;
  static DiaryColours colours(BuildContext context) =>
      Theme.of(context).extension<DiaryColours>() ?? classicColours;
  static const classicColours = DiaryColours(
    card: Colors.white,
    muted: muted,
    border: border,
    selected: Color(0xFFFFEAC6),
    accent: accent,
  );
  static final _themes = <UiThemeKind, ThemeData>{};
  // Premium themes are available here for local previews only. The app root
  // resolves stored preferences through effectiveKind before applying them.
  static ThemeData forKind(UiThemeKind? kind) => kind == null
      ? light
      : _themes.putIfAbsent(kind, () {
          final t = appTheme(kind);
          final s = t.colorScheme;
          return t.copyWith(
            appBarTheme: t.appBarTheme.copyWith(
              centerTitle: true,
              elevation: 0,
            ),
            textTheme: t.textTheme.copyWith(
              bodyLarge: t.textTheme.bodyLarge?.copyWith(height: 1.7),
              bodyMedium: t.textTheme.bodyMedium?.copyWith(height: 1.6),
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: (t.filledButtonTheme.style ?? const ButtonStyle()).merge(
                FilledButton.styleFrom(
                  backgroundColor: s.primary,
                  foregroundColor: s.onPrimary,
                  minimumSize: const Size(48, 52),
                  textStyle: t.textTheme.labelLarge?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: s.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: s.outline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: s.outline),
              ),
            ),
            navigationBarTheme: NavigationBarThemeData(
              backgroundColor: s.surfaceContainerLow,
              indicatorColor: s.primaryContainer,
            ),
            extensions: [
              DiaryColours(
                card: s.surfaceContainerLow,
                muted: s.onSurfaceVariant,
                border: s.outline,
                selected: s.primaryContainer,
                accent: s.primary,
              ),
            ],
          );
        });
  static const background = Color(0xFFFFF9F0);
  static const ink = Color(0xFF5C4A2A);
  static const accent = Color(0xFFF5A623);
  static const muted = Color(0xFF8A7964);
  static Color scoreColor(int score) => score >= 80
      ? const Color(0xFF4CAF82)
      : score >= 50
      ? accent
      : const Color(0xFFE8736B);
  static Color scoreInk(BuildContext context, int score) {
    final base = scoreColor(score);
    final colours = DiaryTheme.colours(context);
    if (colours == classicColours) return base;
    final end = uiForeground(colours.selected);
    for (var i = 0; i <= 100; i++) {
      final ink = Color.lerp(base, end, i / 100)!;
      if (uiContrast(ink, colours.selected) >= 4.5) return ink;
    }
    return end;
  }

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
    extensions: const [classicColours],
  );
}
