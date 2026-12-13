import 'package:flutter/material.dart';

import 'app_colors.dart';

AppColors colorsOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? AppColors.dark
    : AppColors.light;

/// Tokens and sizes follow frontend-v2/src/style.css, not Material defaults.
ThemeData buildAppTheme(AppColors c) {
  final brightness = c == AppColors.dark ? Brightness.dark : Brightness.light;
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: c.border),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: c.bg,
    fontFamily: 'PlusJakartaSans',
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: c.brand,
      onPrimary: Colors.white,
      secondary: c.brand,
      onSecondary: Colors.white,
      error: c.red,
      onError: Colors.white,
      surface: c.surface,
      onSurface: c.text,
    ),
    textTheme: ThemeData(brightness: brightness).textTheme.apply(
      fontFamily: 'PlusJakartaSans',
      fontFamilyFallback: const ['NotoSans'],
      bodyColor: c.text,
      displayColor: c.text,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: Border(bottom: BorderSide(color: c.border)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface2,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: c.brand)),
      labelStyle: TextStyle(fontSize: 13, color: c.text2),
      hintStyle: TextStyle(fontSize: 12, color: c.text3),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        textStyle: const TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontFamilyFallback: ['NotoSans'],
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text2,
        side: BorderSide(color: c.border),
        textStyle: const TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontFamilyFallback: ['NotoSans'],
          fontSize: 12,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        textStyle: const TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontFamilyFallback: ['NotoSans'],
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      side: BorderSide(color: c.border),
      backgroundColor: c.surface2,
      selectedColor: c.brandLight,
      showCheckmark: false,
      labelStyle: TextStyle(color: c.text2, fontSize: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    dividerColor: c.border,
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
  );
}
