import 'package:material_ui/material_ui.dart';

/// Suona 设计令牌（见 docs/03-design-system.md）。
class SuonaColors {
  const SuonaColors({
    required this.bg,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceVariant,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentContainer,
    required this.onAccent,
    required this.danger,
    required this.warning,
  });

  final Color bg;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceVariant;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentContainer;
  final Color onAccent;
  final Color danger;
  final Color warning;

  static const SuonaColors dark = SuonaColors(
    bg: Color(0xFF0E1211),
    surface: Color(0xFF151A18),
    surfaceElevated: Color(0xFF1D2421),
    surfaceVariant: Color(0xFF232B27),
    border: Color(0xFF2A322E),
    textPrimary: Color(0xFFF2F5F3),
    textSecondary: Color(0xFFA4AFA9),
    textTertiary: Color(0xFF6F7B74),
    accent: Color(0xFF2BD483),
    accentContainer: Color(0xFF153D2D),
    onAccent: Color(0xFF06251A),
    danger: Color(0xFFEF6B6B),
    warning: Color(0xFFF0B24A),
  );

  static const SuonaColors light = SuonaColors(
    bg: Color(0xFFF5F7F5),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceVariant: Color(0xFFEDF1EE),
    border: Color(0xFFE2E7E3),
    textPrimary: Color(0xFF14201A),
    textSecondary: Color(0xFF5F6B64),
    textTertiary: Color(0xFF93A099),
    accent: Color(0xFF0E9A62),
    accentContainer: Color(0xFFDCF5E8),
    onAccent: Color(0xFFFFFFFF),
    danger: Color(0xFFD64545),
    warning: Color(0xFFC98A12),
  );

  static SuonaColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

class SuonaRadius {
  static const double control = 8;
  static const double card = 12;
  static const double large = 16;
}

ThemeData buildSuonaTheme(Brightness brightness) {
  final c = brightness == Brightness.dark
      ? SuonaColors.dark
      : SuonaColors.light;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: brightness,
      ).copyWith(
        primary: c.accent,
        onPrimary: c.onAccent,
        secondary: c.accent,
        onSecondary: c.onAccent,
        surface: c.surface,
        onSurface: c.textPrimary,
        error: c.danger,
        onError: Colors.white,
      );
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bg,
  );
  final textTheme = base.textTheme.apply(
    bodyColor: c.textPrimary,
    displayColor: c.textPrimary,
  );
  return base.copyWith(
    textTheme: textTheme,
    dividerColor: c.border,
    cardColor: c.surface,
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: c.accent,
      inactiveTrackColor: c.surfaceVariant,
      thumbColor: c.accent,
      overlayColor: c.accent.withValues(alpha: 0.15),
      trackHeight: 3,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SuonaRadius.control),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.textPrimary,
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SuonaRadius.control),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: c.accent),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceVariant,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(SuonaRadius.control),
        borderSide: BorderSide(color: c.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(SuonaRadius.control),
        borderSide: BorderSide(color: c.border),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent),
    dropdownMenuTheme: base.dropdownMenuTheme,
  );
}
