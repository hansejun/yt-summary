import 'package:flutter/material.dart';

/// 8pt 그리드 간격.
class AppSpacing {
  const AppSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double huge = 48;
}

/// 모서리 반경 (12~16 중심).
class AppRadii {
  const AppRadii._();
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double pill = 999;
}

/// 포인트 컬러 (인디고 → 바이올렛).
class AppAccent {
  const AppAccent._();
  static const Color indigo = Color(0xFF6366F1);
  static const Color violet = Color(0xFF8B5CF6);
  static const LinearGradient gradient = LinearGradient(
    colors: [indigo, violet],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// 테마별 색상 토큰.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentAlt,
    required this.accentSoft,
    required this.onAccent,
    required this.success,
    required this.warning,
    required this.danger,
    required this.skeleton,
  });

  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentAlt;
  final Color accentSoft;
  final Color onAccent;
  final Color success;
  final Color warning;
  final Color danger;
  final Color skeleton;

  static const dark = AppColors(
    bg: Color(0xFF09090B),
    surface: Color(0xFF111113),
    surfaceAlt: Color(0xFF18181B),
    border: Color(0xFF27272A),
    borderStrong: Color(0xFF3F3F46),
    text: Color(0xFFFAFAFA),
    textSecondary: Color(0xFFA1A1AA),
    textTertiary: Color(0xFF71717A),
    accent: Color(0xFF818CF8),
    accentAlt: AppAccent.violet,
    accentSoft: Color(0x266366F1),
    onAccent: Colors.white,
    success: Color(0xFF34D399),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
    skeleton: Color(0xFF1F1F23),
  );

  static const light = AppColors(
    bg: Color(0xFFFAFAFA),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF4F4F5),
    border: Color(0xFFE4E4E7),
    borderStrong: Color(0xFFD4D4D8),
    text: Color(0xFF18181B),
    textSecondary: Color(0xFF52525B),
    textTertiary: Color(0xFF8E8E98),
    accent: AppAccent.indigo,
    accentAlt: AppAccent.violet,
    accentSoft: Color(0x146366F1),
    onAccent: Colors.white,
    success: Color(0xFF059669),
    warning: Color(0xFFB45309),
    danger: Color(0xFFDC2626),
    skeleton: Color(0xFFEDEDF0),
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surfaceAlt: l(surfaceAlt, other.surfaceAlt),
      border: l(border, other.border),
      borderStrong: l(borderStrong, other.borderStrong),
      text: l(text, other.text),
      textSecondary: l(textSecondary, other.textSecondary),
      textTertiary: l(textTertiary, other.textTertiary),
      accent: l(accent, other.accent),
      accentAlt: l(accentAlt, other.accentAlt),
      accentSoft: l(accentSoft, other.accentSoft),
      onAccent: l(onAccent, other.onAccent),
      success: l(success, other.success),
      warning: l(warning, other.warning),
      danger: l(danger, other.danger),
      skeleton: l(skeleton, other.skeleton),
    );
  }
}

/// 타이포그래피 계층 (시스템 폰트).
class AppTextStyles {
  const AppTextStyles(this.c);
  final AppColors c;

  TextStyle get display => TextStyle(
      fontSize: 28,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.6,
      color: c.text);
  TextStyle get title => TextStyle(
      fontSize: 20,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.4,
      color: c.text);
  TextStyle get heading => TextStyle(
      fontSize: 16,
      height: 1.35,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      color: c.text);
  TextStyle get body => TextStyle(
      fontSize: 15, height: 1.55, fontWeight: FontWeight.w400, color: c.text);
  TextStyle get bodySecondary => TextStyle(
      fontSize: 14,
      height: 1.5,
      fontWeight: FontWeight.w400,
      color: c.textSecondary);
  TextStyle get caption => TextStyle(
      fontSize: 12.5,
      height: 1.4,
      fontWeight: FontWeight.w500,
      color: c.textTertiary);
  TextStyle get label => TextStyle(
      fontSize: 13,
      height: 1.2,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
      color: c.textSecondary);
  TextStyle get overline => TextStyle(
      fontSize: 11.5,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
      color: c.textTertiary);
}

extension AppThemeContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
  AppTextStyles get text => AppTextStyles(colors);
}
