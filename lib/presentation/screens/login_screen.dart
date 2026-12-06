import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/theme.dart';
import '../../data/auth/auth_service.dart';
import '../mail_controller.dart';
import '../widgets/common.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _browser() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(mailProvider).loginWithBrowser();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _device() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await ref.read(authProvider).startDeviceLogin();
      if (!mounted) return;
      var cancelled = false;
      final done = ref.read(mailProvider).completeDeviceLogin(code, () => cancelled);
      final dialog = showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Entrar com código'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Abra o endereço abaixo, entre com a sua conta e digite o código:'),
            const SizedBox(height: 12),
            SelectableText(code.verificationUri, style: const TextStyle(color: AraraColors.cyan)),
            const SizedBox(height: 16),
            SelectableText(code.userCode,
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 4)),
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ]),
          actions: [
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: code.userCode)),
              child: const Text('Copiar código'),
            ),
            TextButton(
              onPressed: () => launchUrl(Uri.parse(code.verificationUriComplete ?? code.verificationUri),
                  mode: LaunchMode.externalApplication),
              child: const Text('Abrir'),
            ),
            TextButton(
              onPressed: () {
                cancelled = true;
                Navigator.pop(ctx);
              },
              child: const Text('Cancelar'),
            ),
          ],
        ),
      );
      try {
        await done;
      } finally {
        if (mounted && !cancelled) Navigator.of(context, rootNavigator: true).pop();
      }
      await dialog;
    } on AuthException catch (e) {
      if (mounted && e.message != 'Login cancelado.') setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Center(child: AraraMailLogo(size: 88)),
                const SizedBox(height: 20),
                Text('Arara Mail',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text('E-mail privado do ecossistema Arara.\nSem anúncios e sem rastreadores.',
                    textAlign: TextAlign.center, style: TextStyle(color: muted)),
                const SizedBox(height: 36),
                FilledButton.icon(
                  onPressed: _busy ? null : _browser,
                  icon: const Icon(Icons.login),
                  label: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text('Entrar com a conta Arara Mail'),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _device,
                  icon: const Icon(Icons.pin_outlined),
                  label: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text('Entrar com código'),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => showCreateAddressComingSoon(context),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Flexible(child: Text('Criar endereço @${AppConfig.mailDomain}', overflow: TextOverflow.ellipsis)),
                      SizedBox(width: 8),
                      ComingSoonBadge(),
                    ]),
                  ),
                ),
                if (_busy) ...[
                  const SizedBox(height: 24),
                  const Center(child: CircularProgressIndicator()),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 20),
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AraraColors.rose)),
                ],
                const SizedBox(height: 36),
                Text(
                  'O login acontece na página do próprio servidor (${AppConfig.serverBase.replaceFirst('https://', '')}). '
                  'O app nunca vê nem guarda a sua senha.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
