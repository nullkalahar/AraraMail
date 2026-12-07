import 'package:flutter/material.dart';

import 'arara_tokens.dart';

/// Atalhos de cor usados nas telas, todos vindos dos tokens da marca Arara
/// (AraraBrand/tokens/tokens.json → lib/core/arara_tokens.dart; não edite as cores aqui).
class AraraColors {
  static const Color background = AraraPaleta.noite0;
  static const Color surface = AraraPaleta.noite1;
  static const Color surfaceLight = AraraPaleta.noite2;
  static const Color border = AraraPaleta.noiteLinha;
  static const Color blue = AraraPaleta.azul700;
  /// Indicador de não lida: o único acento da marca.
  static const Color cyan = AraraPaleta.bico;
  static const Color emerald = AraraPaleta.verde;
  /// Ícones de aviso, estrela e selos (não use para texto em fundo claro: veja [warningText]).
  static const Color amber = AraraPaleta.bico;
  static const Color rose = AraraPaleta.vermelho;
  static const Color textPrimary = AraraPaleta.noiteTexto;
  static const Color textSecondary = AraraPaleta.noiteTexto2;

  /// Texto de aviso legível nos dois temas.
  static Color warningText(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? AraraPaleta.bico : AraraPaleta.bicoEscuro;
}

ThemeData araraTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final c = AraraCores.of(brightness);
  final scheme = ColorScheme.fromSeed(seedColor: AraraPaleta.azul700, brightness: brightness).copyWith(
    primary: c.marca,
    onPrimary: c.sobreMarca,
    primaryContainer: c.marcaSuave,
    onPrimaryContainer: c.marcaForte,
    secondary: c.marca,
    onSecondary: c.sobreMarca,
    tertiary: c.acento,
    onTertiary: c.sobreAcento,
    error: c.erro,
    surface: c.superficie,
    onSurface: c.texto,
    onSurfaceVariant: c.texto2,
    surfaceContainerLowest: c.fundo,
    surfaceContainerLow: c.fundo,
    surfaceContainer: c.superficie,
    surfaceContainerHigh: c.superficie2,
    surfaceContainerHighest: c.superficie2,
    outline: c.textoFraco,
    outlineVariant: c.borda,
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'IBMPlexSans',
    colorScheme: scheme,
    scaffoldBackgroundColor: c.fundo,
    appBarTheme: AppBarTheme(
      backgroundColor: c.fundo,
      foregroundColor: c.texto,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    drawerTheme: DrawerThemeData(backgroundColor: c.superficie),
    dividerTheme: DividerThemeData(color: c.borda, space: 1, thickness: 1),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.marca,
      foregroundColor: c.sobreMarca,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AraraMedidas.raioMd)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AraraMedidas.raioMd),
        borderSide: BorderSide(color: c.foco, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AraraMedidas.raioMd)),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(cursorColor: c.foco, selectionColor: c.marcaSuave),
    splashFactory: dark ? InkRipple.splashFactory : InkSparkle.splashFactory,
  );
}

/// Cor estável para o avatar de iniciais de um remetente.
Color avatarColor(String seed) {
  // Tons sóbrios que convivem com o Azul-arara; todos com texto branco legível (≥ 4,5:1).
  const colors = [
    AraraPaleta.azul700,
    AraraPaleta.azul500,
    AraraPaleta.verde,
    AraraPaleta.bicoEscuro,
    AraraPaleta.vermelho,
    AraraPaleta.grafite,
    Color(0xFF2F6474),
    Color(0xFF6A4C93),
  ];
  var h = 0;
  for (final c in seed.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return colors[h % colors.length];
}
