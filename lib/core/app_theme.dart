import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Returns `true` when the active widget tree uses the native macOS HIG style.
bool isMacOsStyle(BuildContext context) {
  return !kIsWeb && Theme.of(context).platform == TargetPlatform.macOS;
}

/// Returns `true` when the active widget tree uses the native iOS Cupertino HIG style.
bool isIosStyle(BuildContext context) {
  return !kIsWeb && Theme.of(context).platform == TargetPlatform.iOS;
}

/// Returns `true` when running with either the macOS or iOS Apple HIG style.
bool isAppleStyle(BuildContext context) {
  return isMacOsStyle(context) || isIosStyle(context);
}

/// Apple Human Interface Guidelines (Sonoma/Sequoia) color tokens for macOS UI.
@immutable
class MacOsPalette extends ThemeExtension<MacOsPalette> {
  final Color accent;
  final Color canvas;
  final Color surface;
  final Color subtleSurface;
  final Color sidebar;
  final Color hairline;
  final Color selectedPill;
  final Color activeGreen;
  final Color textPrimary;
  final Color textSecondary;

  const MacOsPalette({
    required this.accent,
    required this.canvas,
    required this.surface,
    required this.subtleSurface,
    required this.sidebar,
    required this.hairline,
    required this.selectedPill,
    required this.activeGreen,
    required this.textPrimary,
    required this.textSecondary,
  });

  static const MacOsPalette light = MacOsPalette(
    accent: Color(0xFF007AFF),
    canvas: Color(0xFFF5F5F7),
    surface: Color(0xFFFFFFFF),
    subtleSurface: Color(0xFFF2F2F7),
    sidebar: Color(0xFFECECEF),
    hairline: Color(0x1F000000),
    selectedPill: Color(0x24007AFF),
    activeGreen: Color(0xFF34C759),
    textPrimary: Color(0xFF1D1D1F),
    textSecondary: Color(0xFF6E6E73),
  );

  static const MacOsPalette dark = MacOsPalette(
    accent: Color(0xFF0A84FF),
    canvas: Color(0xFF1E1E1E),
    surface: Color(0xFF2A2A2C),
    subtleSurface: Color(0xFF242426),
    sidebar: Color(0xFF252527),
    hairline: Color(0x24FFFFFF),
    selectedPill: Color(0x380A84FF),
    activeGreen: Color(0xFF30D158),
    textPrimary: Color(0xFFF5F5F7),
    textSecondary: Color(0xFF98989D),
  );

  /// Convenience accessor returning the active brightness palette.
  static MacOsPalette of(BuildContext context) {
    final theme = Theme.of(context);
    final ext = theme.extension<MacOsPalette>();
    if (ext != null) return ext;
    return theme.brightness == Brightness.dark ? dark : light;
  }

  @override
  MacOsPalette copyWith({
    Color? accent,
    Color? canvas,
    Color? surface,
    Color? subtleSurface,
    Color? sidebar,
    Color? hairline,
    Color? selectedPill,
    Color? activeGreen,
    Color? textPrimary,
    Color? textSecondary,
  }) {
    return MacOsPalette(
      accent: accent ?? this.accent,
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      subtleSurface: subtleSurface ?? this.subtleSurface,
      sidebar: sidebar ?? this.sidebar,
      hairline: hairline ?? this.hairline,
      selectedPill: selectedPill ?? this.selectedPill,
      activeGreen: activeGreen ?? this.activeGreen,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
    );
  }

  @override
  MacOsPalette lerp(covariant ThemeExtension<MacOsPalette>? other, double t) {
    if (other is! MacOsPalette) return this;
    return MacOsPalette(
      accent: Color.lerp(accent, other.accent, t)!,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      subtleSurface: Color.lerp(subtleSurface, other.subtleSurface, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      selectedPill: Color.lerp(selectedPill, other.selectedPill, t)!,
      activeGreen: Color.lerp(activeGreen, other.activeGreen, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
    );
  }
}

/// Apple Human Interface Guidelines (iOS 17/18) grouped color tokens for iOS UI.
@immutable
class IosPalette extends ThemeExtension<IosPalette> {
  final Color accent;
  final Color canvas;
  final Color surface;
  final Color subtleSurface;
  final Color barBackground;
  final Color hairline;
  final Color selectedFill;
  final Color activeGreen;
  final Color destructiveRed;
  final Color textPrimary;
  final Color textSecondary;

  const IosPalette({
    required this.accent,
    required this.canvas,
    required this.surface,
    required this.subtleSurface,
    required this.barBackground,
    required this.hairline,
    required this.selectedFill,
    required this.activeGreen,
    required this.destructiveRed,
    required this.textPrimary,
    required this.textSecondary,
  });

  static const IosPalette light = IosPalette(
    accent: Color(0xFF007AFF),
    canvas: Color(0xFFF2F2F7),
    surface: Color(0xFFFFFFFF),
    subtleSurface: Color(0xFFEFEFF4),
    barBackground: Color(0xEBF9F9F9),
    hairline: Color(0x29000000),
    selectedFill: Color(0x1F007AFF),
    activeGreen: Color(0xFF34C759),
    destructiveRed: Color(0xFFFF3B30),
    textPrimary: Color(0xFF000000),
    textSecondary: Color(0xFF8E8E93),
  );

  static const IosPalette dark = IosPalette(
    accent: Color(0xFF0A84FF),
    canvas: Color(0xFF000000),
    surface: Color(0xFF1C1C1E),
    subtleSurface: Color(0xFF2C2C2E),
    barBackground: Color(0xEB1C1C1E),
    hairline: Color(0x38FFFFFF),
    selectedFill: Color(0x330A84FF),
    activeGreen: Color(0xFF30D158),
    destructiveRed: Color(0xFFFF453A),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFF8E8E93),
  );

  /// Convenience accessor returning the active brightness palette.
  static IosPalette of(BuildContext context) {
    final theme = Theme.of(context);
    final ext = theme.extension<IosPalette>();
    if (ext != null) return ext;
    return theme.brightness == Brightness.dark ? dark : light;
  }

  @override
  IosPalette copyWith({
    Color? accent,
    Color? canvas,
    Color? surface,
    Color? subtleSurface,
    Color? barBackground,
    Color? hairline,
    Color? selectedFill,
    Color? activeGreen,
    Color? destructiveRed,
    Color? textPrimary,
    Color? textSecondary,
  }) {
    return IosPalette(
      accent: accent ?? this.accent,
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      subtleSurface: subtleSurface ?? this.subtleSurface,
      barBackground: barBackground ?? this.barBackground,
      hairline: hairline ?? this.hairline,
      selectedFill: selectedFill ?? this.selectedFill,
      activeGreen: activeGreen ?? this.activeGreen,
      destructiveRed: destructiveRed ?? this.destructiveRed,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
    );
  }

  @override
  IosPalette lerp(covariant ThemeExtension<IosPalette>? other, double t) {
    if (other is! IosPalette) return this;
    return IosPalette(
      accent: Color.lerp(accent, other.accent, t)!,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      subtleSurface: Color.lerp(subtleSurface, other.subtleSurface, t)!,
      barBackground: Color.lerp(barBackground, other.barBackground, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      selectedFill: Color.lerp(selectedFill, other.selectedFill, t)!,
      activeGreen: Color.lerp(activeGreen, other.activeGreen, t)!,
      destructiveRed: Color.lerp(destructiveRed, other.destructiveRed, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
    );
  }
}

/// Light/dark themes for QuickDrop: Material 3 on Android/Windows, Apple HIG on macOS & iOS.
abstract final class AppTheme {
  static const Color _seedColor = Color(0xFF1565C0);

  static ThemeData get lightTheme => _buildMaterialTheme(Brightness.light);

  static ThemeData get darkTheme => _buildMaterialTheme(Brightness.dark);

  static ThemeData get macOsLightTheme => _buildMacOsTheme(Brightness.light);

  static ThemeData get macOsDarkTheme => _buildMacOsTheme(Brightness.dark);

  static ThemeData get iosLightTheme => _buildIosTheme(Brightness.light);

  static ThemeData get iosDarkTheme => _buildIosTheme(Brightness.dark);

  static ThemeData themeFor(
    Brightness brightness, {
    bool macOs = false,
    bool ios = false,
  }) {
    if (ios) {
      return brightness == Brightness.dark ? iosDarkTheme : iosLightTheme;
    }
    if (macOs) {
      return brightness == Brightness.dark ? macOsDarkTheme : macOsLightTheme;
    }
    return brightness == Brightness.dark ? darkTheme : lightTheme;
  }

  static ThemeData _buildMaterialTheme(Brightness brightness) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: brightness,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surfaceContainerLowest,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
        margin: EdgeInsets.zero,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  static ThemeData _buildMacOsTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final palette = isDark ? MacOsPalette.dark : MacOsPalette.light;
    final baseScheme = ColorScheme.fromSeed(
      seedColor: palette.accent,
      brightness: brightness,
    );
    final colorScheme = baseScheme.copyWith(
      primary: palette.accent,
      onPrimary: Colors.white,
      primaryContainer: palette.selectedPill,
      onPrimaryContainer: palette.accent,
      surface: palette.surface,
      onSurface: palette.textPrimary,
      onSurfaceVariant: palette.textSecondary,
      surfaceContainerLowest: palette.canvas,
      surfaceContainerLow: palette.subtleSurface,
      surfaceContainerHighest: isDark
          ? const Color(0xFF3A3A3C)
          : const Color(0xFFE5E5EA),
      outlineVariant: palette.hairline,
      outline: isDark ? const Color(0x3DFFFFFF) : const Color(0x2E000000),
    );

    final baseText =
        (isDark ? ThemeData.dark() : ThemeData.light()).textTheme.apply(
          bodyColor: palette.textPrimary,
          displayColor: palette.textPrimary,
        );
    final macText = baseText.copyWith(
      titleLarge: baseText.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
      ),
      titleMedium: baseText.titleMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
      titleSmall: baseText.titleSmall?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
      bodyLarge: baseText.bodyLarge?.copyWith(fontSize: 14),
      bodyMedium: baseText.bodyMedium?.copyWith(fontSize: 13),
      bodySmall: baseText.bodySmall?.copyWith(
        fontSize: 12,
        color: palette.textSecondary,
      ),
      labelSmall: baseText.labelSmall?.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w500,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      platform: TargetPlatform.macOS,
      colorScheme: colorScheme,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      scaffoldBackgroundColor: palette.canvas,
      textTheme: macText,
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: palette.accent,
        scaffoldBackgroundColor: palette.canvas,
        barBackgroundColor: palette.sidebar,
      ),
      extensions: <ThemeExtension<dynamic>>[palette],
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 52,
        backgroundColor: palette.canvas,
        foregroundColor: palette.textPrimary,
        titleTextStyle: macText.titleMedium?.copyWith(fontSize: 15),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: palette.hairline, width: 0.8),
        ),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        elevation: 16,
        backgroundColor: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.hairline, width: 0.8),
        ),
        titleTextStyle: macText.titleMedium?.copyWith(fontSize: 15),
      ),
      dividerTheme: DividerThemeData(
        color: palette.hairline,
        thickness: 0.75,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: palette.accent,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          elevation: 0,
          foregroundColor: palette.textPrimary,
          backgroundColor: palette.surface,
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          side: BorderSide(color: palette.hairline, width: 0.9),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.accent,
          minimumSize: const Size(0, 30),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return palette.activeGreen;
          }
          return isDark ? const Color(0xFF48484A) : const Color(0xFFD1D1D6);
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: isDark ? const Color(0xFF1F1F21) : Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 9,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: palette.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: palette.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: palette.accent, width: 1.5),
        ),
      ),
      listTileTheme: ListTileThemeData(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        iconColor: palette.accent,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  static ThemeData _buildIosTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final palette = isDark ? IosPalette.dark : IosPalette.light;
    final baseScheme = ColorScheme.fromSeed(
      seedColor: palette.accent,
      brightness: brightness,
    );
    final colorScheme = baseScheme.copyWith(
      primary: palette.accent,
      onPrimary: Colors.white,
      primaryContainer: palette.selectedFill,
      onPrimaryContainer: palette.accent,
      secondaryContainer: palette.subtleSurface,
      onSecondaryContainer: palette.textPrimary,
      surface: palette.surface,
      onSurface: palette.textPrimary,
      onSurfaceVariant: palette.textSecondary,
      surfaceContainerLowest: palette.canvas,
      surfaceContainerLow: palette.subtleSurface,
      surfaceContainerHighest: isDark
          ? const Color(0xFF3A3A3C)
          : const Color(0xFFE5E5EA),
      outlineVariant: palette.hairline,
      outline: isDark ? const Color(0x47FFFFFF) : const Color(0x33000000),
      error: palette.destructiveRed,
    );

    final baseText =
        (isDark ? ThemeData.dark() : ThemeData.light()).textTheme.apply(
          bodyColor: palette.textPrimary,
          displayColor: palette.textPrimary,
        );
    final iosText = baseText.copyWith(
      titleLarge: baseText.titleLarge?.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      titleMedium: baseText.titleMedium?.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
      ),
      titleSmall: baseText.titleSmall?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
      bodyLarge: baseText.bodyLarge?.copyWith(fontSize: 16),
      bodyMedium: baseText.bodyMedium?.copyWith(fontSize: 15),
      bodySmall: baseText.bodySmall?.copyWith(
        fontSize: 13,
        color: palette.textSecondary,
      ),
      labelSmall: baseText.labelSmall?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      platform: TargetPlatform.iOS,
      colorScheme: colorScheme,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      scaffoldBackgroundColor: palette.canvas,
      textTheme: iosText,
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: palette.accent,
        scaffoldBackgroundColor: palette.canvas,
        barBackgroundColor: palette.barBackground,
      ),
      extensions: <ThemeExtension<dynamic>>[palette],
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 44,
        backgroundColor: palette.barBackground,
        foregroundColor: palette.textPrimary,
        titleTextStyle: iosText.titleMedium?.copyWith(fontSize: 17),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide.none,
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: DividerThemeData(
        color: palette.hairline,
        thickness: 0.5,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: palette.accent,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          elevation: 0,
          foregroundColor: palette.accent,
          backgroundColor: palette.subtleSurface,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.2,
          ),
          side: BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.accent,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return palette.activeGreen;
          }
          return isDark ? const Color(0xFF39393D) : const Color(0xFFE9E9EA);
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        iconColor: palette.accent,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// Formats a byte count into a human-readable string (e.g., `"2.4 MB"`).
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';

  const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unitIndex = 0;

  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }

  return '${value.toStringAsFixed(1)} ${units[unitIndex]}';
}
