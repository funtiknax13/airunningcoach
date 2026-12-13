import 'package:flutter/material.dart';

/// Прямой перенос CSS-переменных из frontend-v2/public/tools/*/index.html
/// (:root{...} и [data-theme="dark"]{...}) — держим один в один с вебом,
/// а не с дефолтной Material-палитрой, чтобы инструмент выглядел как
/// тот же продукт, а не отдельное безликое Flutter-приложение.
class AppColors {
  final Color brand, brandHover, brandLight, brandGlow;
  final Color bg, surface, surface2, surface3;
  final Color border, border2;
  final Color text, text2, text3;
  final Color green, greenDim, red, yellow, yellowDim, blue;

  const AppColors({
    required this.brand,
    required this.brandHover,
    required this.brandLight,
    required this.brandGlow,
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.border,
    required this.border2,
    required this.text,
    required this.text2,
    required this.text3,
    required this.green,
    required this.greenDim,
    required this.red,
    required this.yellow,
    required this.yellowDim,
    required this.blue,
  });

  static const light = AppColors(
    brand: Color(0xFFF85C1E),
    brandHover: Color(0xFFE04A0D),
    brandLight: Color(0x1AF85C1E),
    brandGlow: Color(0x40F85C1E),
    bg: Color(0xFFF0F2F5),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF7F8FA),
    surface3: Color(0xFFEEF0F3),
    border: Color(0xFFE5E7EB),
    border2: Color(0xFFD1D5DB),
    text: Color(0xFF111827),
    text2: Color(0xFF4B5563),
    text3: Color(0xFF9CA3AF),
    green: Color(0xFF16A34A),
    greenDim: Color(0x1A16A34A),
    red: Color(0xFFDC2626),
    yellow: Color(0xFFD97706),
    yellowDim: Color(0x1AD97706),
    blue: Color(0xFF2563EB),
  );

  static const dark = AppColors(
    brand: Color(0xFFF85C1E),
    brandHover: Color(0xFFE04A0D),
    brandLight: Color(0x1AF85C1E),
    brandGlow: Color(0x40F85C1E),
    bg: Color(0xFF0D1117),
    surface: Color(0xFF161B22),
    surface2: Color(0xFF1C2128),
    surface3: Color(0xFF21262D),
    border: Color(0x14F0F6FC),
    border2: Color(0x24F0F6FC),
    text: Color(0xFFF0F6FC),
    text2: Color(0xFF8B949E),
    text3: Color(0xFF484F58),
    green: Color(0xFF3FB950),
    greenDim: Color(0x1F3FB950),
    red: Color(0xFFF85149),
    yellow: Color(0xFFD29922),
    yellowDim: Color(0x1AD97706),
    blue: Color(0xFF58A6FF),
  );
}

/// Радиусы — те же именованные шаги, что --r/--r-md/--r-lg/--r-xl в CSS.
class AppRadius {
  static const r = 10.0;
  static const rMd = 14.0;
  static const rLg = 18.0;
  static const rXl = 24.0;
}
