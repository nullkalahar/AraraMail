// Gerado por tools/build_tokens.py a partir de tokens/tokens.json. Não edite à mão.
import 'package:flutter/material.dart';

/// Cores primitivas da marca Arara.
abstract final class AraraPaleta {
  static const azul50 = Color(0xFFF0F3FC);
  static const azul100 = Color(0xFFE3E9F9);
  static const azul300 = Color(0xFF93A9EC);
  static const azul500 = Color(0xFF3461D1);
  static const azul700 = Color(0xFF1D3B8F);
  static const azul900 = Color(0xFF0E1D45);
  static const bico = Color(0xFFF2B33D);
  static const bicoEscuro = Color(0xFF8A5A00);
  static const papel = Color(0xFFF7F6F2);
  static const areia = Color(0xFFE9E6DE);
  static const linha = Color(0xFFD9D5CB);
  static const pedra = Color(0xFF6E6A62);
  static const grafite = Color(0xFF2A2A2E);
  static const tinta = Color(0xFF141416);
  static const branco = Color(0xFFFFFFFF);
  static const noite0 = Color(0xFF101216);
  static const noite1 = Color(0xFF171A20);
  static const noite2 = Color(0xFF1F232B);
  static const noiteLinha = Color(0xFF2E333D);
  static const noiteTexto = Color(0xFFEDEBE5);
  static const noiteTexto2 = Color(0xFFB4B0A7);
  static const noitePedra = Color(0xFF8E8A81);
  static const verde = Color(0xFF1E7A52);
  static const verdeClaro = Color(0xFF5FC596);
  static const ambar = Color(0xFF9A6200);
  static const ambarClaro = Color(0xFFF2B33D);
  static const vermelho = Color(0xFFB3261E);
  static const vermelhoClaro = Color(0xFFF2867F);
}

/// Papéis de cor por tema (claro/escuro).
class AraraCores {
  final Color fundo;
  final Color superficie;
  final Color superficie2;
  final Color borda;
  final Color texto;
  final Color texto2;
  final Color textoFraco;
  final Color marca;
  final Color marcaForte;
  final Color marcaSuave;
  final Color sobreMarca;
  final Color link;
  final Color foco;
  final Color acento;
  final Color sobreAcento;
  final Color sucesso;
  final Color aviso;
  final Color erro;
  const AraraCores({required this.fundo, required this.superficie, required this.superficie2, required this.borda, required this.texto, required this.texto2, required this.textoFraco, required this.marca, required this.marcaForte, required this.marcaSuave, required this.sobreMarca, required this.link, required this.foco, required this.acento, required this.sobreAcento, required this.sucesso, required this.aviso, required this.erro});
  static const claro = AraraCores(fundo: AraraPaleta.papel, superficie: AraraPaleta.branco, superficie2: AraraPaleta.areia, borda: AraraPaleta.linha, texto: AraraPaleta.tinta, texto2: AraraPaleta.grafite, textoFraco: AraraPaleta.pedra, marca: AraraPaleta.azul700, marcaForte: AraraPaleta.azul900, marcaSuave: AraraPaleta.azul100, sobreMarca: AraraPaleta.branco, link: AraraPaleta.azul700, foco: AraraPaleta.azul500, acento: AraraPaleta.bico, sobreAcento: AraraPaleta.tinta, sucesso: AraraPaleta.verde, aviso: AraraPaleta.ambar, erro: AraraPaleta.vermelho);
  static const escuro = AraraCores(fundo: AraraPaleta.noite0, superficie: AraraPaleta.noite1, superficie2: AraraPaleta.noite2, borda: AraraPaleta.noiteLinha, texto: AraraPaleta.noiteTexto, texto2: AraraPaleta.noiteTexto2, textoFraco: AraraPaleta.noitePedra, marca: AraraPaleta.azul500, marcaForte: AraraPaleta.azul300, marcaSuave: AraraPaleta.azul900, sobreMarca: AraraPaleta.branco, link: AraraPaleta.azul300, foco: AraraPaleta.azul300, acento: AraraPaleta.bico, sobreAcento: AraraPaleta.tinta, sucesso: AraraPaleta.verdeClaro, aviso: AraraPaleta.ambarClaro, erro: AraraPaleta.vermelhoClaro);
  static AraraCores of(Brightness b) => b == Brightness.dark ? escuro : claro;
}

abstract final class AraraTipo {
  static const familia = 'IBM Plex Sans';
  static const familiaMono = 'IBM Plex Mono';
  static const double tXs = 12;
  static const double tSm = 14;
  static const double tMd = 16;
  static const double tLg = 20;
  static const double tXl = 24;
  static const double t2xl = 32;
  static const double t3xl = 44;
}

abstract final class AraraMedidas {
  static const double raioSm = 6;
  static const double raioMd = 10;
  static const double raioLg = 16;
  static const double espaco1 = 4;
  static const double espaco2 = 8;
  static const double espaco3 = 12;
  static const double espaco4 = 16;
  static const double espaco5 = 24;
  static const double espaco6 = 32;
  static const double espaco7 = 48;
  static const double espaco8 = 64;
}
