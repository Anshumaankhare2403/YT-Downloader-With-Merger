import 'package:flutter/material.dart';

class AppColors {
  static const canvasBg = Color(0xFFF6F4F0);
  static const canvasCard = Color(0xFFFFFFFF);
  static const canvasBorder = Color(0xFFE4DFD5);
  static const canvasText = Color(0xFF141416);
  static const canvasMuted = Color(0xFF575760);

  static const inkBg = Color(0xFF09090B);
  static const inkCard = Color(0xFF121215);
  static const inkElevated = Color(0xFF18181D);
  static const inkBorder = Color(0xFF222226);
  static const inkText = Color(0xFFF4F4F6);
  static const inkMuted = Color(0xFFA1A1AA);

  static const emerald = Color(0xFF10B981);
  static const crimson = Color(0xFFEF4444);
  static const amber = Color(0xFFF59E0B);
}

class AppTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.canvasBg,
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF121214),
        onPrimary: Colors.white,
        surface: AppColors.canvasCard,
        onSurface: AppColors.canvasText,
        outline: AppColors.canvasBorder,
      ),
      cardColor: AppColors.canvasCard,
      dividerColor: AppColors.canvasBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.canvasBg,
        foregroundColor: AppColors.canvasText,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
    );
  }

  static ThemeData dark() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.inkBg,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.inkText,
        onPrimary: AppColors.inkBg,
        surface: AppColors.inkCard,
        onSurface: AppColors.inkText,
        outline: AppColors.inkBorder,
      ),
      cardColor: AppColors.inkCard,
      dividerColor: AppColors.inkBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.inkBg,
        foregroundColor: AppColors.inkText,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
    );
  }
}
