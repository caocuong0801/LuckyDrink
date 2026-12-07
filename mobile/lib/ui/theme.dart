import 'package:material_ui/material_ui.dart';

/// Colour tokens from the Asset Producer's style guide.
abstract final class Palette {
  static const navy = Color(0xFF10172A);
  static const surface = Color(0xFF1C2740);
  static const lime = Color(0xFFC8F05A);
  static const coral = Color(0xFFFF6B6B);
  static const cyan = Color(0xFF58D6E7);
  static const text = Color(0xFFF7F9FC);
  static const muted = Color(0xFFA9B5CC);
  static const slate = Color(0xFF3A4766);
  static const yellow = Color(0xFFFFD60A);

  /// One fixed colour per player slot (join order), up to 8 players.
  static const avatars = [
    lime,
    coral,
    cyan,
    Color(0xFFFFC857),
    Color(0xFFB28DFF),
    Color(0xFF6EE7A8),
    Color(0xFFFF9F6B),
    Color(0xFF7FB2FF),
  ];
}

ThemeData buildTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Palette.lime,
        brightness: Brightness.dark,
      ).copyWith(
        primary: Palette.lime,
        onPrimary: Palette.navy,
        secondary: Palette.cyan,
        error: Palette.coral,
        surface: Palette.surface,
        onSurface: Palette.text,
      );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.navy,
    canvasColor: Palette.navy,
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Palette.surface,
      contentTextStyle: const TextStyle(color: Palette.text, fontSize: 15),
      shape: shape,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: shape,
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        disabledBackgroundColor: Palette.slate,
        disabledForegroundColor: Palette.muted,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: shape,
        foregroundColor: Palette.text,
        side: const BorderSide(color: Palette.slate, width: 2),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      labelStyle: const TextStyle(color: Palette.muted),
    ),
  );
}
