import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/theme.dart';

class AraraMailLogo extends StatelessWidget {
  final double size;
  const AraraMailLogo({super.key, this.size = 72});
  @override
  Widget build(BuildContext context) => SvgPicture.asset('assets/arara_mail.svg', width: size, height: size);
}

class InitialsAvatar extends StatelessWidget {
  final String name;
  final double radius;
  const InitialsAvatar(this.name, {super.key, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.isEmpty
        ? '?'
        : (parts.length == 1 ? parts.first.substring(0, 1) : parts.first.substring(0, 1) + parts.last.substring(0, 1))
            .toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: avatarColor(name.toLowerCase()),
      child: Text(initials,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: radius * 0.75)),
    );
  }
}

/// "14:05", "ontem", "3 dez", "3 dez 2025".
String shortDate(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  if (day == today) return DateFormat.Hm('pt_BR').format(d);
  if (day == today.subtract(const Duration(days: 1))) return 'ontem';
  if (d.year == now.year) return DateFormat('d MMM', 'pt_BR').format(d);
  return DateFormat('d MMM y', 'pt_BR').format(d);
}

String longDate(DateTime d) => DateFormat("EEE, d 'de' MMM 'de' y, HH:mm", 'pt_BR').format(d);

String humanSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';
}

void showSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

class ComingSoonBadge extends StatelessWidget {
  const ComingSoonBadge({super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: AraraColors.amber.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AraraColors.amber.withValues(alpha: 0.4)),
        ),
        child: Text('Em breve',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AraraColors.warningText(context))),
      );
}

/// Aviso: a criação de endereços ainda não está aberta ao público.
Future<void> showCreateAddressComingSoon(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.schedule, color: AraraColors.amber, size: 36),
      title: const Text('Criação de endereços em breve'),
      content: const Text(
        'Por enquanto o Arara Mail é usado só pela equipe Arara. '
        'Em breve você poderá criar o seu endereço @${AppConfig.mailDomain}.\n\n'
        'Enquanto isso, o AraraShield já está disponível e é 100% grátis: '
        'bloqueia anúncios, pop-ups e rastreadores.',
      ),
      actions: [
        TextButton(
          onPressed: () => launchUrl(Uri.parse(AppConfig.shieldUrl), mode: LaunchMode.externalApplication),
          child: const Text('Conhecer o AraraShield'),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendi')),
      ],
    ),
  );
}

Future<String?> askText(BuildContext context,
    {required String title, String initial = '', String hint = '', String confirm = 'Salvar'}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(confirm)),
      ],
    ),
  );
}

Future<bool> confirmDialog(BuildContext context, String title, String body, {String confirm = 'Confirmar'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(confirm)),
      ],
    ),
  );
  return r ?? false;
}
