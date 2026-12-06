import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../auth/auth_service.dart';
import '../jmap/jmap_client.dart';
import '../settings.dart';

const _taskName = 'araramail.check';
const _lastCheckKey = 'lastNotifiedAt';

final FlutterLocalNotificationsPlugin notifications = FlutterLocalNotificationsPlugin();

const _channel = AndroidNotificationDetails(
  'new_mail',
  'Novos e-mails',
  channelDescription: 'Mensagens novas na caixa de entrada',
  importance: Importance.high,
  priority: Priority.high,
  category: AndroidNotificationCategory.email,
);

Future<void> initNotifications() async {
  await notifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
  );
}

Future<void> requestNotificationPermission() async {
  await notifications
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
}

/// Verificação em segundo plano (app fechado): a cada ~15 min o Android
/// acorda o app, que busca mensagens novas e não lidas na caixa de entrada.
Future<void> scheduleBackgroundCheck() async {
  await Workmanager().initialize(callbackDispatcher);
  await Workmanager().registerPeriodicTask(
    _taskName,
    _taskName,
    frequency: const Duration(minutes: 15),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}

Future<void> cancelBackgroundCheck() => Workmanager().cancelByUniqueName(_taskName);

/// Marca "agora" como já notificado (ao abrir o app, não notifica o que o
/// usuário já viu).
Future<void> markNotifiedUntilNow() async {
  final p = await SharedPreferences.getInstance();
  await p.setString(_lastCheckKey, DateTime.now().toUtc().toIso8601String());
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await checkNewMail();
    } catch (_) {
      // Sem rede ou sem login: tenta de novo na próxima janela.
    }
    return true;
  });
}

Future<void> checkNewMail() async {
  final settings = await AppSettings.load();
  if (!settings.notifications) return;
  final auth = AuthService();
  if (!await auth.isLoggedIn) return;
  final client = JmapClient(auth);
  final boxes = await client.mailboxes();
  final inbox = boxes.where((m) => m.role == 'inbox').firstOrNull;
  if (inbox == null) return;

  final prefs = await SharedPreferences.getInstance();
  final last = DateTime.tryParse(prefs.getString(_lastCheckKey) ?? '') ??
      DateTime.now().toUtc().subtract(const Duration(minutes: 20));
  final r = await client.query(mailboxId: inbox.id, limit: 20, collapseThreads: false);
  final fresh = r.emails.where((e) => !e.seen && e.receivedAt.toUtc().isAfter(last)).toList();
  await prefs.setString(_lastCheckKey, DateTime.now().toUtc().toIso8601String());
  if (fresh.isEmpty) return;

  await initNotifications();
  if (fresh.length <= 3) {
    for (final e in fresh) {
      await notifications.show(
        id: e.id.hashCode & 0x7fffffff,
        title: e.from.isEmpty ? 'Nova mensagem' : e.from.first.display,
        body: e.subject.isEmpty ? e.preview : e.subject,
        notificationDetails: const NotificationDetails(android: _channel),
      );
    }
  } else {
    await notifications.show(
      id: 1,
      title: '${fresh.length} mensagens novas',
      body: fresh.map((e) => e.from.isEmpty ? e.subject : e.from.first.display).take(4).join(', '),
      notificationDetails: const NotificationDetails(android: _channel),
    );
  }
}
