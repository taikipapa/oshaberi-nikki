import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/ui_theme.dart';

// Palette and semantic colour derivation adopted from PixelArtEditor-next
// 2ddca2b5975d19811063334b49474494f4591db8. Diary geometry stays separate.
const themeBases = <UiThemeKind, List<int>>{
  UiThemeKind.mint: [0xfff5f4ef, 0xffeaf2ef, 0xff00695f, 0xff99ede0],
  UiThemeKind.blue: [0xfff0f5fa, 0xffe0eaf4, 0xff285d98, 0xffa9d2fa],
  UiThemeKind.pink: [0xfffff4f6, 0xfff7e3ea, 0xffac436e, 0xfff5b3cd],
  UiThemeKind.dark: [0xff20242a, 0xff353b43, 0xff596b82, 0xff95a8bf],
  UiThemeKind.purple: [0xfff6f2fa, 0xffeae1f3, 0xff70549f, 0xffd2b8ef],
  UiThemeKind.orange: [0xfffff7ed, 0xfff7e9d6, 0xffb66a29, 0xffffd09a],
  UiThemeKind.beige: [0xfff7f2e9, 0xffede2d2, 0xff806347, 0xffdcc5a6],
  UiThemeKind.monochrome: [0xfff5f5f5, 0xffe6e6e6, 0xff373737, 0xffc8c8c8],
  UiThemeKind.retroGreen: [0xfff1f3e8, 0xffe1e7d2, 0xff526d43, 0xffb8ce9b],
  UiThemeKind.lemon: [0xfffffdf0, 0xfff5ebc5, 0xff8a720b, 0xfff7de69],
  UiThemeKind.coral: [0xfffff3ee, 0xfff5dcd3, 0xffb64f43, 0xffffa697],
  UiThemeKind.sky: [0xfff0fafd, 0xffd6edf5, 0xff267f9f, 0xffa3e3f5],
  UiThemeKind.matcha: [0xfff5f7ed, 0xffe2ebd5, 0xff557e26, 0xffb5d77b],
  UiThemeKind.wineRed: [0xfffaf0f3, 0xffebd7e0, 0xff812644, 0xffda9bb3],
  UiThemeKind.navy: [0xff182334, 0xff293a52, 0xff3866a6, 0xff9abce8],
  UiThemeKind.chocolate: [0xff302520, 0xff49362d, 0xff966044, 0xffd6aa86],
  UiThemeKind.blackGold: [0xff191919, 0xff30302c, 0xffa58835, 0xffe4ce88],
  UiThemeKind.aqua: [0xffedfaf9, 0xffd2efee, 0xff007c86, 0xff83dde2],
  UiThemeKind.mochaPink: [0xfff6eeea, 0xffebdad4, 0xff926966, 0xffd6a8a5],
  UiThemeKind.lime: [0xfff7faeb, 0xffe9f0cb, 0xff657e1f, 0xffd0e879],
  UiThemeKind.midnightPurple: [0xff241d32, 0xff392d4b, 0xff8865b4, 0xffc6a6ef],
  UiThemeKind.khaki: [0xff30372a, 0xff454e3b, 0xff78875a, 0xffc2ce9e],
  UiThemeKind.darkTeal: [0xff192f30, 0xff294546, 0xff39877f, 0xff93cec1],
  UiThemeKind.bordeaux: [0xff351f29, 0xff50303d, 0xffa05470, 0xffdca6b8],
  UiThemeKind.darkForest: [0xff1d3025, 0xff2c4535, 0xff4f8b65, 0xffa3cdb0],
  UiThemeKind.slate: [0xff2b3035, 0xff404950, 0xff71818b, 0xffb9c9d1],
  UiThemeKind.darkTerracotta: [0xff382923, 0xff503a30, 0xffb17657, 0xffe3b79b],
  UiThemeKind.dustyMauve: [0xff352e35, 0xff4b404b, 0xff94768f, 0xffd1b9cf],
  UiThemeKind.oliveBrown: [0xff353326, 0xff4c4937, 0xff928753, 0xffd3c89b],
};

double uiContrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
}

Color uiForeground(Color background) =>
    uiContrast(Colors.black, background) > uiContrast(Colors.white, background)
    ? Colors.black
    : Colors.white;

/// Label color for filled buttons. Light fills use a deep, soft shade of the
/// same hue instead of pure black; dark fills keep white.
Color softButtonInk(Color fill, {Color? shade}) {
  if (uiForeground(fill) == Colors.white) return Colors.white;
  final hsl = HSLColor.fromColor(fill);
  return _actionInk(
    shade ??
        hsl
            .withSaturation(hsl.saturation.clamp(0.0, .45))
            .withLightness(.27)
            .toColor(),
    [fill],
  );
}

/// Placeholder color, clearly lighter than entered text but still readable.
Color hintInk(Color ink, Color surface) {
  for (var i = 0; i < 100; i++) {
    final value = Color.lerp(surface, ink, i / 100)!;
    if (uiContrast(value, surface) >= 3) return value;
  }
  return ink;
}

Color premiumThanksInk(Color background) => _actionInk(
  uiForeground(background) == Colors.white
      ? const Color(0xffffd76b)
      : const Color(0xffa87900),
  [background],
);

Color? calendarInk(int weekday, Color surface, {bool holiday = false}) {
  final red = holiday || weekday == DateTime.sunday;
  if (!red && weekday != DateTime.saturday) return null;
  final dark = uiForeground(surface) == Colors.white;
  final base = red
      ? (dark ? const Color(0xFFFF9090) : const Color(0xFFC02632))
      : (dark ? const Color(0xFF86C0FF) : const Color(0xFF185CB5));
  return _actionInk(base, [surface]);
}

Color voiceControlInk(Color accent, Color background, Color surface) =>
    _actionInk(accent, [
      background,
      surface,
      Color.alphaBlend(accent.withValues(alpha: .09), background),
    ], minimum: 3);

Color _actionInk(Color primary, List<Color> surfaces, {double minimum = 4.5}) {
  final end = uiForeground(surfaces.first);
  for (var i = 0; i <= 100; i++) {
    final value = Color.lerp(primary, end, i / 100)!;
    if (surfaces.every((bg) => uiContrast(value, bg) >= minimum)) return value;
  }
  return end;
}

final _themes = <UiThemeKind, ThemeData>{};
ThemeData appTheme(UiThemeKind kind) => _themes.putIfAbsent(kind, () {
  if (kind == UiThemeKind.mint) {
    // Keep every existing Material role/component default, including canvas UI.
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xfff5f4ef),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff28776e),
        brightness: Brightness.light,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xfff5f4ef),
        scrolledUnderElevation: 0,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
  final colours = themeBases[kind]!.map(Color.new).toList();
  final bg = colours[0],
      card = colours[1],
      primary = colours[2],
      accent = colours[3];
  final dark = kind.isDark;
  final brightness = dark ? Brightness.dark : Brightness.light;
  final ink = dark ? const Color(0xfff5f5f5) : const Color(0xff1c1b1f);
  final muted = dark ? const Color(0xffd4d9e0) : const Color(0xff49454f);
  final outline = dark ? const Color(0xffb8c1ce) : const Color(0xff686868);
  final action = _actionInk(primary, [bg, card]);
  // Dark inherited text is light: selected containers need their own dark role.
  final selectedSurface = dark ? Color.lerp(bg, accent, .32)! : accent;
  final scheme =
      ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
        primary: primary,
        onPrimary: uiForeground(primary),
        primaryContainer: selectedSurface,
        onPrimaryContainer: uiForeground(selectedSurface),
        secondary: action,
        onSecondary: uiForeground(action),
        secondaryContainer: selectedSurface,
        onSecondaryContainer: uiForeground(selectedSurface),
        tertiary: accent,
        onTertiary: uiForeground(accent),
        surface: bg,
        onSurface: ink,
        onSurfaceVariant: muted,
        surfaceContainerLowest: bg,
        surfaceContainerLow: card,
        surfaceContainer: card,
        surfaceContainerHigh: card,
        surfaceContainerHighest: card,
        surfaceTint: Colors.transparent,
        outline: outline,
        outlineVariant: outline,
      );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
      systemOverlayStyle: dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
    ),
    listTileTheme: ListTileThemeData(
      selectedColor: uiForeground(selectedSurface),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? uiForeground(selectedSurface)
              : null,
        ),
      ),
    ),
    // Approved base colours stay exact. New themes use the derived action ink
    // for small selected controls/borders where a base primary lacks 3:1.
    radioTheme: kind.index >= UiThemeKind.lemon.index
        ? RadioThemeData(
            fillColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? null
                  : states.contains(WidgetState.selected)
                  ? action
                  : outline,
            ),
          )
        : null,
    checkboxTheme: kind.index >= UiThemeKind.lemon.index
        ? CheckboxThemeData(
            fillColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? null
                  : states.contains(WidgetState.selected)
                  ? action
                  : null,
            ),
            checkColor: WidgetStatePropertyAll(uiForeground(action)),
          )
        : null,
    filledButtonTheme:
        kind.index >= UiThemeKind.lemon.index &&
            (uiContrast(primary, bg) < 3 || uiContrast(primary, card) < 3)
        ? FilledButtonThemeData(
            style: FilledButton.styleFrom(side: BorderSide(color: action)),
          )
        : null,
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: action),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(foregroundColor: action),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
});

List<Color> themeSwatchColours(UiThemeKind kind) {
  final t = appTheme(kind);
  return [
    t.scaffoldBackgroundColor,
    t.colorScheme.surfaceContainerLow,
    t.colorScheme.primary,
    kind == UiThemeKind.mint
        ? t.colorScheme.primaryContainer
        : Color(themeBases[kind]![3]),
  ];
}
