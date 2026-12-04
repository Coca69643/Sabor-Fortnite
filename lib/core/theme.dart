import 'package:flutter/material.dart';

abstract final class GameColors {
  static const ink = Color(0xFF101C35);
  static const panel = Color(0xE6182948);
  static const yellow = Color(0xFFFFD875);
  static const mint = Color(0xFF70EFBB);
  static const blue = Color(0xFF68DCFF);
  static const violet = Color(0xFF9982FF);
}

ThemeData gameTheme() => ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: GameColors.ink,
      colorScheme: ColorScheme.fromSeed(
          seedColor: GameColors.blue, brightness: Brightness.dark),
      fontFamily: 'Rajdhani',
    );
