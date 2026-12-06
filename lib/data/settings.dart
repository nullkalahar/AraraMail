import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SwipeAction {
  archive('Arquivar', Icons.archive_outlined),
  trash('Lixeira', Icons.delete_outline),
  read('Lida / não lida', Icons.mark_email_read_outlined),
  star('Estrela', Icons.star_outline),
  none('Nada', Icons.block);

  final String label;
  final IconData icon;
  const SwipeAction(this.label, this.icon);
}

/// Preferências locais do app (nada disso sai do aparelho).
class AppSettings {
  final ThemeMode themeMode;
  final bool appLock;
  final bool notifications;
  final SwipeAction swipeLeft;
  final SwipeAction swipeRight;

  const AppSettings({
    this.themeMode = ThemeMode.dark,
    this.appLock = false,
    this.notifications = true,
    this.swipeLeft = SwipeAction.trash,
    this.swipeRight = SwipeAction.archive,
  });

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? appLock,
    bool? notifications,
    SwipeAction? swipeLeft,
    SwipeAction? swipeRight,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        appLock: appLock ?? this.appLock,
        notifications: notifications ?? this.notifications,
        swipeLeft: swipeLeft ?? this.swipeLeft,
        swipeRight: swipeRight ?? this.swipeRight,
      );

  static Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    SwipeAction swipe(String k, SwipeAction d) =>
        SwipeAction.values.firstWhere((s) => s.name == p.getString(k), orElse: () => d);
    return AppSettings(
      themeMode: ThemeMode.values.firstWhere((m) => m.name == p.getString('theme'),
          orElse: () => ThemeMode.dark),
      appLock: p.getBool('appLock') ?? false,
      notifications: p.getBool('notifications') ?? true,
      swipeLeft: swipe('swipeLeft', SwipeAction.trash),
      swipeRight: swipe('swipeRight', SwipeAction.archive),
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('theme', themeMode.name);
    await p.setBool('appLock', appLock);
    await p.setBool('notifications', notifications);
    await p.setString('swipeLeft', swipeLeft.name);
    await p.setString('swipeRight', swipeRight.name);
  }
}
