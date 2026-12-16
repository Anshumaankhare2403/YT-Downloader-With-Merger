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
  static ThemeData light() => _buildTheme(
        brightness: Brightness.light,
        background: AppColors.canvasBg,
        card: AppColors.canvasCard,
        border: AppColors.canvasBorder,
        foreground: AppColors.canvasText,
        muted: AppColors.canvasMuted,
        primary: const Color(0xFF121214),
        onPrimary: Colors.white,
        splashAlpha: 0.08,
        highlightAlpha: 0.05,
      );

  static ThemeData dark() => _buildTheme(
        brightness: Brightness.dark,
        background: AppColors.inkBg,
        card: AppColors.inkCard,
        border: AppColors.inkBorder,
        foreground: AppColors.inkText,
        muted: AppColors.inkMuted,
        primary: AppColors.inkText,
        onPrimary: AppColors.inkBg,
        splashAlpha: 0.10,
        highlightAlpha: 0.06,
      );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required Color background,
    required Color card,
    required Color border,
    required Color foreground,
    required Color muted,
    required Color primary,
    required Color onPrimary,
    required double splashAlpha,
    required double highlightAlpha,
  }) {
    final splash = foreground.withValues(alpha: splashAlpha);
    final highlight = foreground.withValues(alpha: highlightAlpha);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: background,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: primary,
        onPrimary: onPrimary,
        secondary: foreground,
        onSecondary: onPrimary,
        secondaryContainer: foreground,
        onSecondaryContainer: onPrimary,
        surface: card,
        onSurface: foreground,
        outline: border,
        error: AppColors.crimson,
        onError: Colors.white,
      ),
      cardColor: card,
      dividerColor: border,
      splashColor: splash,
      highlightColor: highlight,
      hoverColor: highlight,
      focusColor: splash,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: foreground,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        indicatorColor: foreground,
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed)) return splash;
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused)) {
            return highlight;
          }
          return null;
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: onPrimary);
          }
          return IconThemeData(color: muted);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: foreground,
            );
          }
          return TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: muted,
          );
        }),
      ),
    );
  }
}
