import 'package:flutter/material.dart';

/// Apple HIG 风格设计 token 与全局主题。
///
/// 参考 apple-design-skill 的 references/tokens.md、references/hig/typography.md：
/// - 正文 17pt、辅助 15pt、说明 13pt、最小 11pt
/// - 使用语义化 ColorScheme 颜色，不硬编码黑白；浅/深色两套一致
class AppTheme {
  static const Color seed = Color(0xFF2E7D5B);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );
    final isLight = brightness == Brightness.light;
    final background = isLight
        ? const Color(0xFFF2F2F7) // iOS systemGroupedBackground
        : const Color(0xFF000000);
    final theme = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: background,
        foregroundColor: scheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 1,
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: kCardShadowColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kCardRadius),
          side: BorderSide.none,
        ),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dividerTheme: DividerThemeData(
        thickness: 0.5,
        space: 1,
        color: scheme.outlineVariant,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: 0.14),
        shadowColor: kCardShadowColor,
        elevation: 0,
        height: 66,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: kHeroBottom,
        foregroundColor: Colors.white,
        focusColor: kHeroTop,
        hoverColor: kHeroTop,
        elevation: 4,
        highlightElevation: 8,
        shape: const CircleBorder(),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide.none,
        labelStyle: TextStyle(fontSize: 12, color: scheme.onSurface),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
    );
    final baseText = theme.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    return theme.copyWith(
      textTheme: baseText.copyWith(
        bodyLarge: baseText.bodyLarge?.copyWith(fontSize: 17, height: 1.35),
        bodyMedium: baseText.bodyMedium?.copyWith(fontSize: 15, height: 1.35),
        bodySmall: baseText.bodySmall?.copyWith(fontSize: 13, height: 1.3),
        titleLarge: baseText.titleLarge?.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: baseText.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
        titleSmall: baseText.titleSmall?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        labelLarge: baseText.labelLarge?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        labelSmall: baseText.labelSmall?.copyWith(fontSize: 11),
      ),
    );
  }
}

const Color kExpenseColor = Color(0xFFE0533D);
const Color kIncomeColor = Color(0xFF2E7D5B);
const Color kTransferColor = Color(0xFF3B82F6);

/// 视觉升级 token（2026-12）：hero 渐变卡、柔和阴影、统一圆角。
/// 参考：深绿余额卡钱包类记账 App 的首页语言（大渐变卡 + 装饰圆 + 胶囊月份切换）。
const double kCardRadius = 20;
const Color kCardShadowColor = Color(0x1F123C2E);
const Color kHeroTop = Color(0xFF2A9D72);
const Color kHeroBottom = Color(0xFF14604A);
const Color kHeroAccent = Color(0xFF8CEBC3);

/// 卡片级柔和投影（替代发丝描边）。
List<BoxShadow> kSoftShadow([Color? color]) => [
  BoxShadow(
    color: color ?? const Color(0x14123C2E),
    blurRadius: 18,
    offset: const Offset(0, 6),
  ),
];

/// 快捷入口配色循环（智能截图/截图导入/文本/语音/模板）。
const List<Color> kQuickActionPalette = [
  Color(0xFF7C5CFC), // violet
  Color(0xFF2F86D2), // blue
  Color(0xFFE8A33D), // amber
  Color(0xFFE4577E), // rose
  Color(0xFF2AA8A0), // teal
];
