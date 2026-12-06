import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../../data/jmap/models.dart';
import '../../data/settings.dart';
import '../../data/sync/background.dart';
import '../mail_controller.dart';
import '../widgets/common.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  Quota? _quota;

  @override
  void initState() {
    super.initState();
    ref.read(mailProvider).client.quota().then((q) {
      if (mounted) setState(() => _quota = q);
    }).catchError((_) {});
  }

  Future<void> _pickSwipe(String title, SwipeAction current, void Function(SwipeAction) onPick) async {
    final v = await showDialog<SwipeAction>(
      context: context,
      builder: (ctx) => SimpleDialog(title: Text(title), children: [
        RadioGroup<SwipeAction>(
          groupValue: current,
          onChanged: (x) => Navigator.pop(ctx, x),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final a in SwipeAction.values)
              RadioListTile<SwipeAction>(value: a, title: Text(a.label), secondary: Icon(a.icon)),
          ]),
        ),
      ]),
    );
    if (v != null) onPick(v);
  }

  @override
  Widget build(BuildContext context) {
    final mail = ref.watch(mailProvider);
    final settingsCtl = ref.watch(settingsProvider);
    final s = settingsCtl.value;
    final identity = mail.identities.firstOrNull;
    final q = _quota;

    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(children: [
        const _Section('Conta'),
        ListTile(
          leading: const Icon(Icons.account_circle_outlined),
          title: Text(identity?.name.isNotEmpty == true ? identity!.name : mail.username),
          subtitle: Text(identity?.email ?? mail.username),
        ),
        if (q != null)
          ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: Text('Espaço usado: ${humanSize(q.used)}${q.limit != null ? ' de ${humanSize(q.limit!)}' : ''}'),
            subtitle: q.limit != null && q.limit! > 0
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: LinearProgressIndicator(value: (q.used / q.limit!).clamp(0, 1).toDouble()),
                  )
                : null,
          ),
        ListTile(
          leading: const Icon(Icons.draw_outlined),
          title: const Text('Assinatura'),
          subtitle: Text(identity == null || identity.textSignature.isEmpty ? 'Nenhuma' : identity.textSignature,
              maxLines: 2, overflow: TextOverflow.ellipsis),
          enabled: identity != null,
          onTap: () async {
            final v = await Navigator.push<String>(
                context, MaterialPageRoute(builder: (_) => _TextEditor('Assinatura', identity!.textSignature)));
            if (v == null) return;
            try {
              await mail.client.updateSignature(identity!.id, v);
              mail.identities = await mail.client.identities();
              setState(() {});
              if (context.mounted) showSnack(context, 'Assinatura salva');
            } catch (e) {
              if (context.mounted) showSnack(context, friendlyError(e));
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.beach_access_outlined),
          title: const Text('Resposta automática de férias'),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const _VacationScreen())),
        ),
        ListTile(
          leading: const Icon(Icons.alternate_email),
          title: const Text('Criar novo endereço'),
          trailing: const ComingSoonBadge(),
          onTap: () => showCreateAddressComingSoon(context),
        ),
        const _Section('Aparência e gestos'),
        ListTile(
          leading: const Icon(Icons.dark_mode_outlined),
          title: const Text('Tema'),
          trailing: SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ThemeMode.dark, label: Text('Escuro')),
              ButtonSegment(value: ThemeMode.light, label: Text('Claro')),
              ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
            ],
            selected: {s.themeMode},
            onSelectionChanged: (v) => settingsCtl.update(s.copyWith(themeMode: v.first)),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.swipe_right_outlined),
          title: const Text('Deslizar para a direita'),
          subtitle: Text(s.swipeRight.label),
          onTap: () => _pickSwipe('Deslizar para a direita', s.swipeRight,
              (v) => settingsCtl.update(s.copyWith(swipeRight: v))),
        ),
        ListTile(
          leading: const Icon(Icons.swipe_left_outlined),
          title: const Text('Deslizar para a esquerda'),
          subtitle: Text(s.swipeLeft.label),
          onTap: () =>
              _pickSwipe('Deslizar para a esquerda', s.swipeLeft, (v) => settingsCtl.update(s.copyWith(swipeLeft: v))),
        ),
        const _Section('Privacidade e segurança'),
        SwitchListTile(
          secondary: const Icon(Icons.fingerprint),
          title: const Text('Bloquear o app'),
          subtitle: const Text('Pede digital, rosto ou PIN do aparelho ao abrir'),
          value: s.appLock,
          onChanged: (v) async {
            if (v) {
              final auth = LocalAuthentication();
              final ok = await auth.isDeviceSupported() &&
                  await auth.authenticate(localizedReason: 'Confirme para ativar o bloqueio do Arara Mail');
              if (!ok) {
                if (context.mounted) showSnack(context, 'Não foi possível ativar o bloqueio.');
                return;
              }
            }
            settingsCtl.update(s.copyWith(appLock: v));
          },
        ),
        const ListTile(
          leading: Icon(Icons.shield_outlined),
          title: Text('Imagens externas'),
          subtitle: Text('Sempre bloqueadas até você tocar em "Carregar", para evitar rastreadores de abertura.'),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.notifications_outlined),
          title: const Text('Notificações'),
          subtitle: const Text('Mensagens novas na caixa de entrada (verificação a cada ~15 min)'),
          value: s.notifications,
          onChanged: (v) async {
            await settingsCtl.update(s.copyWith(notifications: v));
            if (v) {
              await requestNotificationPermission();
              await scheduleBackgroundCheck();
            } else {
              await cancelBackgroundCheck();
            }
          },
        ),
        const _Section(''),
        ListTile(
          leading: const Icon(Icons.logout, color: Colors.redAccent),
          title: const Text('Sair da conta', style: TextStyle(color: Colors.redAccent)),
          onTap: () async {
            if (!await confirmDialog(context, 'Sair da conta?', 'O cache de mensagens deste aparelho será apagado.',
                confirm: 'Sair')) {
              return;
            }
            await mail.logout();
            if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
          },
        ),
        const Padding(
          padding: EdgeInsets.all(24),
          child: Text('Arara Mail · código aberto (MPL 2.0)', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
        ),
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  const _Section(this.title);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(title,
            style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700, fontSize: 13)),
      );
}

class _TextEditor extends StatefulWidget {
  final String title;
  final String initial;
  const _TextEditor(this.title, this.initial);
  @override
  State<_TextEditor> createState() => _TextEditorState();
}

class _TextEditorState extends State<_TextEditor> {
  late final _c = TextEditingController(text: widget.initial);
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title), actions: [
          TextButton(onPressed: () => Navigator.pop(context, _c.text), child: const Text('Salvar')),
        ]),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _c,
            maxLines: null,
            minLines: 6,
            autofocus: true,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ),
      );
}

class _VacationScreen extends ConsumerStatefulWidget {
  const _VacationScreen();
  @override
  ConsumerState<_VacationScreen> createState() => _VacationScreenState();
}

class _VacationScreenState extends ConsumerState<_VacationScreen> {
  bool? _enabled;
  final _subject = TextEditingController();
  final _text = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.read(mailProvider).client.vacation().then((v) {
      if (!mounted) return;
      setState(() {
        _enabled = v.enabled;
        _subject.text = v.subject;
        _text.text = v.text;
      });
    }).catchError((Object e) {
      if (mounted) setState(() => _error = friendlyError(e));
    });
  }

  Future<void> _save() async {
    try {
      await ref.read(mailProvider).client.setVacation(VacationResponse(_enabled ?? false, _subject.text, _text.text));
      if (mounted) {
        showSnack(context, 'Resposta automática salva');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Resposta de férias'),
          actions: [if (_enabled != null) TextButton(onPressed: _save, child: const Text('Salvar'))],
        ),
        body: _error != null
            ? Center(child: Text(_error!))
            : _enabled == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(padding: const EdgeInsets.all(16), children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Ativar resposta automática'),
                      value: _enabled!,
                      onChanged: (v) => setState(() => _enabled = v),
                    ),
                    TextField(controller: _subject, decoration: const InputDecoration(labelText: 'Assunto (opcional)')),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _text,
                      minLines: 5,
                      maxLines: null,
                      decoration: const InputDecoration(labelText: 'Mensagem', border: OutlineInputBorder()),
                    ),
                  ]),
      );
}
