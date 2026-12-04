import 'package:flutter/material.dart';

abstract final class GameColors {
  static const ink = Color(0xFF102B40);
  static const panel = Color(0xE6173047);
  static const yellow = Color(0xFFFFD34E);
  static const mint = Color(0xFF70EFAB);
  static const blue = Color(0xFF68CDFF);
}

ThemeData gameTheme() => ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: GameColors.ink,
      colorScheme: ColorScheme.fromSeed(
        seedColor: GameColors.yellow,
        brightness: Brightness.dark,
      ),
      fontFamily: 'sans-serif',
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: GameColors.yellow,
          foregroundColor: GameColors.ink,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          textStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
