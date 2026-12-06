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

class AraraMailApp extends ConsumerWidget {
  const AraraMailApp({super.key});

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
      home: const _Gate(),
    );
  }
}

/// Decide a tela inicial: bloqueio (se ativado), login ou caixa de entrada.
class _Gate extends ConsumerStatefulWidget {
  const _Gate();
  @override
  ConsumerState<_Gate> createState() => _GateState();
}

class _GateState extends ConsumerState<_Gate> with WidgetsBindingObserver {
  bool _unlocked = false;
  bool _authenticating = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  Future<void> _boot() async {
    final settings = ref.read(settingsProvider);
    await settings.load();
    if (!settings.value.appLock) _unlocked = true;
    if (mounted) setState(() {});
    if (!_unlocked) await _unlock();
    await ref.read(mailProvider).start();
    if (ref.read(mailProvider).loggedIn == true && settings.value.notifications) {
      await requestNotificationPermission();
      await scheduleBackgroundCheck();
    }
  }

  Future<void> _unlock() async {
    if (_authenticating) return;
    _authenticating = true;
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: 'Desbloqueie o Arara Mail',
        persistAcrossBackgrounding: true,
      );
      if (mounted) setState(() => _unlocked = ok);
    } catch (_) {
      if (mounted) setState(() => _unlocked = false);
    } finally {
      _authenticating = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(settingsProvider).value.appLock;
    if (state == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (state == AppLifecycleState.resumed) {
      // Bloqueia de novo depois de 1 minuto em segundo plano.
      if (lock && _pausedAt != null && DateTime.now().difference(_pausedAt!) > const Duration(minutes: 1)) {
        setState(() => _unlocked = false);
        _unlock();
      }
      final mail = ref.read(mailProvider);
      if (mail.loggedIn == true) {
        mail.refresh(full: true, quiet: true);
        markNotifiedUntilNow();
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
    final settings = ref.watch(settingsProvider);
    final mail = ref.watch(mailProvider);
    if (!settings.loaded || (mail.loggedIn == null && _unlocked)) {
      return const Scaffold(body: Center(child: AraraMailLogo(size: 96)));
    }
    if (!_unlocked) {
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const AraraMailLogo(size: 96),
            const SizedBox(height: 24),
            const Text('Arara Mail está bloqueado'),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: _unlock, icon: const Icon(Icons.lock_open), label: const Text('Desbloquear')),
          ]),
        ),
      );
    }
    return mail.loggedIn == true ? const InboxScreen() : const LoginScreen();
  }
}
