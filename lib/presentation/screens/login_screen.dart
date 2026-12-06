import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  final _account = TextEditingController();
  final _password = TextEditingController();
  final _otp = TextEditingController();
  bool _busy = false;
  bool _showPassword = false;
  bool _needOtp = false;
  String? _error;

  @override
  void dispose() {
    _account.dispose();
    _password.dispose();
    _otp.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final typed = _account.text.trim();
    final password = _password.text;
    if (typed.isEmpty || password.isEmpty) {
      setState(() => _error = 'Informe o endereço e a senha.');
      return;
    }
    if (_needOtp && _otp.text.trim().isEmpty) {
      setState(() => _error = 'Informe o código de verificação.');
      return;
    }
    // Como no Gmail: "lucas" e "lucas@araramail.com.br" entram na mesma conta;
    // outros domínios precisam ser digitados por inteiro.
    final account = AppConfig.loginAddress(typed);
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(mailProvider).login(account, password, otp: _needOtp ? _otp.text.trim() : null);
      TextInput.finishAutofillContext();
    } on MfaRequired {
      if (mounted) setState(() => _needOtp = true);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _back() => setState(() {
        _needOtp = false;
        _otp.clear();
        _error = null;
      });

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
                const SizedBox(height: 32),
                AutofillGroup(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (!_needOtp) ...[
                      TextField(
                        controller: _account,
                        enabled: !_busy,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email, AutofillHints.username],
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Usuário',
                          hintText: 'seunome',
                          prefixIcon: const Icon(Icons.person_outline),
                          // O domínio aparece ao lado enquanto não se digita "@".
                          suffixText: _account.text.contains('@') ? null : '@${AppConfig.mailDomain}',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _password,
                        enabled: !_busy,
                        obscureText: !_showPassword,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Senha',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _showPassword ? 'Ocultar senha' : 'Mostrar senha',
                            icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                            onPressed: () => setState(() => _showPassword = !_showPassword),
                          ),
                        ),
                      ),
                    ] else ...[
                      Text('Verificação em duas etapas',
                          textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Text('Digite o código de 6 dígitos do seu app autenticador.',
                          textAlign: TextAlign.center, style: TextStyle(color: muted)),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _otp,
                        enabled: !_busy,
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        maxLength: 8,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        onSubmitted: (_) => _submit(),
                        style: const TextStyle(fontSize: 24, letterSpacing: 6),
                        decoration: const InputDecoration(border: OutlineInputBorder(), counterText: ''),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: _busy
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_needOtp ? 'Verificar' : 'Entrar'),
                      ),
                    ),
                    if (_needOtp)
                      TextButton(onPressed: _busy ? null : _back, child: const Text('Voltar')),
                  ]),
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
                if (_error != null) ...[
                  const SizedBox(height: 20),
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AraraColors.rose)),
                ],
                const SizedBox(height: 36),
                Text(
                  'A senha vai direto e cifrada para ${AppConfig.serverBase.replaceFirst('https://', '')} '
                  'e não fica guardada no aparelho: o app guarda só um acesso que pode ser revogado.',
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
