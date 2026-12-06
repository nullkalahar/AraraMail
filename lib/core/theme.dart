import 'package:flutter/material.dart';

/// Paleta do ecossistema Arara (a mesma família de cores do AraraShield).
class AraraColors {
  static const Color background = Color(0xFF060A12);
  static const Color surface = Color(0xFF0C1322);
  static const Color surfaceLight = Color(0xFF131D33);
  static const Color border = Color(0xFF1E2C4A);
  static const Color blue = Color(0xFF2563EB);
  static const Color cyan = Color(0xFF00C8E0);
  static const Color emerald = Color(0xFF10B981);
  static const Color amber = Color(0xFFF59E0B);
  static const Color rose = Color(0xFFF43F5E);
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);
}

ThemeData araraTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: AraraColors.blue,
    brightness: brightness,
    surface: dark ? AraraColors.surface : const Color(0xFFF7F9FC),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? AraraColors.background : const Color(0xFFF0F5FA),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? AraraColors.background : const Color(0xFFF0F5FA),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: dark ? AraraColors.surface : Colors.white,
    ),
    dividerTheme: DividerThemeData(
      color: dark ? AraraColors.border : const Color(0xFFE2E8F0),
      space: 1,
      thickness: 1,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AraraColors.blue,
      foregroundColor: Colors.white,
    ),
  );
}

/// Cor estável para o avatar de iniciais de um remetente.
Color avatarColor(String seed) {
  const colors = [
    Color(0xFF2563EB),
    Color(0xFF0891B2),
    Color(0xFF059669),
    Color(0xFFD97706),
    Color(0xFFDC2626),
    Color(0xFF7C3AED),
    Color(0xFFDB2777),
    Color(0xFF4F46E5),
  ];
  var h = 0;
  for (final c in seed.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return colors[h % colors.length];
}
