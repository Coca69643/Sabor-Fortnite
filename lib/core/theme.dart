import 'package:flutter/material.dart';

abstract final class GameColors {
  static const ink = Color(0xFF2E4749);
  static const panel = Color(0xF2F5EFDF);
  static const yellow = Color(0xFFE5B94E);
  static const mint = Color(0xFF668A50);
  static const blue = Color(0xFF568BA2);
  static const violet = Color(0xFFB48057);
}

ThemeData gameTheme() => ThemeData(
      brightness: Brightness.light,
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xFFF5EFDF),
      colorScheme: ColorScheme.fromSeed(
          seedColor: GameColors.blue, brightness: Brightness.light),
      fontFamily: 'Rajdhani',
    );
