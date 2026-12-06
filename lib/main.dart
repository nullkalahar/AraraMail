import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:local_auth/local_auth.dart';

import 'core/theme.dart';
import 'data/sync/background.dart';
import 'presentation/mail_controller.dart';
import 'presentation/screens/inbox_screen.dart';
import 'presentation/screens/login_screen.dart';
import 'presentation/widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');
  await initNotifications();
  runApp(const ProviderScope(child: AraraMailApp()));
}

/// App completo; [home] só é trocado nos testes.
class AraraMailApp extends ConsumerWidget {
  final Widget home;
  const AraraMailApp({super.key, this.home = const _Gate()});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return MaterialApp(
      title: 'Arara Mail',
      debugShowCheckedModeBanner: false,
      theme: araraTheme(Brightness.light),
      darkTheme: araraTheme(Brightness.dark),
      themeMode: settings.value.themeMode,
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // O bloqueio fica acima do Navigator: cobre qualquer tela aberta,
      // inclusive uma mensagem que estava sendo lida.
      builder: (context, child) => _LockGuard(child: child ?? const SizedBox.shrink()),
      home: home,
    );
  }
}

/// Bloqueio por biometria ou PIN do aparelho (opcional, nas Configurações).
/// Pede ao abrir o app e ao voltar depois de 1 minuto em segundo plano.
class _LockGuard extends ConsumerStatefulWidget {
  final Widget child;
  const _LockGuard({required this.child});
  @override
  ConsumerState<_LockGuard> createState() => _LockGuardState();
}

class _LockGuardState extends ConsumerState<_LockGuard> with WidgetsBindingObserver {
  bool _locked = true;
  bool _decided = false;
  bool _authenticating = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    final settings = ref.read(settingsProvider);
    if (!settings.loaded) await settings.load();
    if (!mounted) return;
    setState(() {
      _decided = true;
      _locked = settings.value.appLock;
    });
    if (_locked) await _unlock();
  }

  Future<void> _unlock() async {
    if (_authenticating) return;
    _authenticating = true;
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: 'Desbloqueie o Arara Mail',
        persistAcrossBackgrounding: true,
      );
      if (mounted && ok) setState(() => _locked = false);
    } catch (_) {
      // Sem biometria nem PIN, ou cancelado: continua bloqueado, com o botão.
    } finally {
      _authenticating = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // O próprio diálogo de biometria pode pausar o app: não conta como saída.
    if (state == AppLifecycleState.paused && !_authenticating) _pausedAt = DateTime.now();
    if (state == AppLifecycleState.resumed) {
      final away = _pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      final lock = ref.read(settingsProvider).value.appLock;
      if (lock && !_locked && !_authenticating && away > const Duration(minutes: 1)) {
        setState(() => _locked = true);
        _unlock();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lockEnabled = ref.watch(settingsProvider.select((s) => s.value.appLock));
    final showLock = !_decided || (_locked && lockEnabled);
    return Stack(children: [
      // Enquanto bloqueado, o conteúdo não é desenhado e não recebe toques.
      Offstage(offstage: showLock, child: TickerMode(enabled: !showLock, child: widget.child)),
      if (showLock)
        Positioned.fill(
          child: Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Center(
              child: !_decided
                  ? const AraraMailLogo(size: 96)
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      const AraraMailLogo(size: 96),
                      const SizedBox(height: 24),
                      const Text('Arara Mail está bloqueado'),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _unlock,
                        icon: const Icon(Icons.fingerprint),
                        label: const Text('Desbloquear'),
                      ),
                    ]),
            ),
          ),
        ),
    ]);
  }
}

/// Tela inicial: login ou caixa de entrada.
class _Gate extends ConsumerStatefulWidget {
  const _Gate();
  @override
  ConsumerState<_Gate> createState() => _GateState();
}

class _GateState extends ConsumerState<_Gate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  Future<void> _boot() async {
    final settings = ref.read(settingsProvider);
    if (!settings.loaded) await settings.load();
    final mail = ref.read(mailProvider);
    await mail.start();
    if (mail.loggedIn == true && settings.value.notifications) {
      await requestNotificationPermission();
      await scheduleBackgroundCheck();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final mail = ref.read(mailProvider);
    if (mail.loggedIn == true) {
      mail.refresh(full: true, quiet: true);
      markNotifiedUntilNow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mail = ref.watch(mailProvider);
    if (mail.loggedIn == null) {
      return const Scaffold(body: Center(child: AraraMailLogo(size: 96)));
    }
    return mail.loggedIn == true ? const InboxScreen() : const LoginScreen();
  }
}
