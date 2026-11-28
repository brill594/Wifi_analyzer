import 'package:flutter/material.dart';

/// Material 3 二次元风格简洁主题（纯色层次 + 细描边，零磨玻璃）
/// - 亮色模式：清透天空靛蓝 + 樱花粉 + 薄荷青
/// - 深色模式：冬日下午暖阳（暖可可暮色底 + 琥珀金阳光主色 + 蜜桃橘/暖茶点缀）
class AppTheme {
  // 亮色：清透二次元蓝粉
  static const Color _lightPrimary = Color(0xFF4C6EF5);
  static const Color _lightSecondary = Color(0xFFEA6798);
  static const Color _lightTertiary = Color(0xFF12B8A6);

  // 深色：冬日下午的阳光（暖琥珀金 + 落日珊瑚 + 暖青茶）
  static const Color _darkPrimary = Color(0xFFF4BC74);
  static const Color _darkSecondary = Color(0xFFF0917E);
  static const Color _darkTertiary = Color(0xFFC5CE88);

  static ThemeData light() {
    final base = ColorScheme.fromSeed(
      seedColor: _lightPrimary,
      brightness: Brightness.light,
      primary: _lightPrimary,
      secondary: _lightSecondary,
      tertiary: _lightTertiary,
      surface: const Color(0xFFF6F8FF),
    );
    final scheme = base.copyWith(
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFFAFBFD),
      surfaceContainer: const Color(0xFFF0F4FF),
      surfaceContainerHigh: const Color(0xFFE7EEFF),
      outlineVariant: const Color(0xFFDCE4F7),
    );
    return _buildTheme(scheme);
  }

  static ThemeData dark() {
    final base = ColorScheme.fromSeed(
      seedColor: _darkPrimary,
      brightness: Brightness.dark,
      primary: _darkPrimary,
      secondary: _darkSecondary,
      tertiary: _darkTertiary,
      surface: const Color(0xFF161210),
    );
    final scheme = base.copyWith(
      onSurface: const Color(0xFFF6ECE2),
      onSurfaceVariant: const Color(0xFFC6B5A5),
      primaryContainer: const Color(0xFF47331D),
      onPrimaryContainer: const Color(0xFFFFDFB5),
      secondaryContainer: const Color(0xFF4A2A24),
      onSecondaryContainer: const Color(0xFFFFD6CE),
      tertiaryContainer: const Color(0xFF363A22),
      onTertiaryContainer: const Color(0xFFE5ECBA),
      surfaceContainerLowest: const Color(0xFF1F1A17),
      surfaceContainerLow: const Color(0xFF241E1B),
      surfaceContainer: const Color(0xFF2B2420),
      surfaceContainerHigh: const Color(0xFF352C27),
      outlineVariant: const Color(0xFF453932),
      error: const Color(0xFFFF8A80),
      errorContainer: const Color(0xFF4E2320),
      onErrorContainer: const Color(0xFFFFDAD6),
    );
    return _buildTheme(scheme);
  }

  static ThemeData _buildTheme(ColorScheme scheme) {
    final isDark = scheme.brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          );
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        selectedColor: scheme.primaryContainer,
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.primaryContainer;
            }
            return scheme.surfaceContainerLowest;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.onPrimaryContainer;
            }
            return scheme.onSurfaceVariant;
          }),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? scheme.surfaceContainerHigh : const Color(0xFF1F2740),
        contentTextStyle: TextStyle(
          color: isDark ? scheme.onSurface : Colors.white,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  /// 频谱曲线调色板（深色采用冬日午后暖阳色系，亮色采用清透二次元色系）
  static List<Color> spectrumPalette(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const [
        Color(0xFFF6BD60), // 暖阳蜂蜜金
        Color(0xFFF28482), // 落日珊瑚粉
        Color(0xFFC5CE88), // 暖抹茶嫩绿
        Color(0xFFF5A26B), // 冬日蜜橘橙
        Color(0xFFE2A0C7), // 暮霞樱花粉
        Color(0xFF98C9B8), // 雾松青茶
        Color(0xFFF7D98C), // 奶油浅鹅黄
        Color(0xFFE07A5F), // 暖陶红
      ];
    }
    return const [
      Color(0xFF3B6CF5), // 清澄蓝
      Color(0xFFE64980), // 樱桃粉
      Color(0xFF0CA678), // 翠薄荷
      Color(0xFFF08C00), // 琥珀橙
      Color(0xFF7950F2), // 鸢尾紫
      Color(0xFF0B93A8), // 湖水青
      Color(0xFFE03131), // 朱砂红
      Color(0xFF5C940D), // 嫩芽绿
    ];
  }

  static Color signalColor(int rssi, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    if (rssi >= -55) return dark ? const Color(0xFFB8D482) : const Color(0xFF0CA678);
    if (rssi >= -67) return dark ? const Color(0xFFF4BC74) : const Color(0xFF3B6CF5);
    if (rssi >= -78) return dark ? const Color(0xFFF5A26B) : const Color(0xFFE67700);
    return dark ? const Color(0xFFF28482) : const Color(0xFFE03131);
  }
}
