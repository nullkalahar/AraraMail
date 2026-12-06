import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth/auth_service.dart';
import '../data/cache/cache_store.dart';
import '../data/jmap/jmap_client.dart';
import '../data/jmap/models.dart';
import '../data/settings.dart';
import '../data/sync/background.dart';
import '../data/sync/push_service.dart';

final authProvider = Provider<AuthService>((ref) => AuthService());
final clientProvider = Provider<JmapClient>((ref) => JmapClient(ref.watch(authProvider)));
final mailProvider = ChangeNotifierProvider<MailController>(
    (ref) => MailController(ref.watch(authProvider), ref.watch(clientProvider), CacheStore()));
final settingsProvider = ChangeNotifierProvider<SettingsController>((ref) => SettingsController());

class SettingsController extends ChangeNotifier {
  AppSettings value = const AppSettings();
  bool loaded = false;

  Future<void> load() async {
    value = await AppSettings.load();
    loaded = true;
    notifyListeners();
  }

  Future<void> update(AppSettings v) async {
    value = v;
    notifyListeners();
    await v.save();
  }
}

/// Mensagem de erro legível para o usuário.
String friendlyError(Object e) {
  if (e is JmapException || e is AuthException) return e.toString();
  if (e is NotLoggedIn) return 'Sua sessão expirou. Entre de novo.';
  if (e is DioException) {
    return switch (e.type) {
      DioExceptionType.connectionError ||
      DioExceptionType.connectionTimeout ||
      DioExceptionType.receiveTimeout =>
        'Sem conexão com o servidor.',
      _ => 'O servidor recusou o pedido (${e.response?.statusCode ?? 'erro'}).',
    };
  }
  return 'Algo deu errado. Tente de novo.';
}

/// Estado da caixa de e-mail: pastas, lista atual, busca e ações.
class MailController extends ChangeNotifier {
  final AuthService auth;
  final JmapClient client;
  final CacheStore cache;

  MailController(this.auth, this.client, this.cache);

  bool? loggedIn;
  List<Mailbox> mailboxes = [];
  String? mailboxId;
  List<EmailSummary> emails = [];
  int total = 0;
  bool loading = false;
  bool loadingMore = false;
  String? error;
  String? search;
  List<Identity> identities = [];
  String username = '';
  PushService? _push;
  Timer? _debounce;
  int _generation = 0;

  Mailbox? get current => mailboxes.where((m) => m.id == mailboxId).firstOrNull;
  Mailbox? role(String r) => mailboxes.where((m) => m.role == r).firstOrNull;
  bool get hasMore => search == null && emails.length < total;

  /// Endereços já vistos, para sugerir no campo "Para".
  List<EmailAddress> get knownAddresses {
    final seen = <String, EmailAddress>{};
    for (final e in emails) {
      for (final a in [...e.from, ...e.to]) {
        seen.putIfAbsent(a.email.toLowerCase(), () => a);
      }
    }
    return seen.values.toList();
  }

  Future<void> start() async {
    loggedIn = await auth.isLoggedIn;
    notifyListeners();
    if (loggedIn!) await _afterLogin();
  }

  Future<void> _afterLogin() async {
    loggedIn = true;
    final cachedBoxes = await cache.mailboxes();
    if (cachedBoxes != null && mailboxes.isEmpty) {
      mailboxes = cachedBoxes;
      mailboxId ??= role('inbox')?.id;
      if (mailboxId != null) emails = await cache.list(mailboxId!) ?? [];
      notifyListeners();
    }
    await refresh(full: true);
    try {
      final s = await client.ensureSession();
      username = s.username;
      identities = await client.identities();
      notifyListeners();
    } catch (_) {}
    _push ??= PushService(client, auth, _onServerChange)..start();
    await markNotifiedUntilNow();
  }

  Future<void> loginWithBrowser() async {
    await auth.loginWithBrowser();
    await _afterLogin();
  }

  Future<void> completeDeviceLogin(DeviceCode code, bool Function() cancelled) async {
    await auth.pollDeviceCode(code, cancelled: cancelled);
    await _afterLogin();
  }

  void _onServerChange() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => refresh(full: true, quiet: true));
  }

  Future<void> refresh({bool full = false, bool quiet = false}) async {
    final gen = ++_generation;
    if (!quiet) {
      loading = true;
      error = null;
      notifyListeners();
    }
    try {
      if (full || mailboxes.isEmpty) {
        mailboxes = await client.mailboxes();
        await cache.saveMailboxes(mailboxes);
        if (mailboxId == null || current == null) mailboxId = role('inbox')?.id ?? mailboxes.firstOrNull?.id;
      }
      final r = await client.query(mailboxId: search == null ? mailboxId : null, text: search);
      if (gen != _generation) return;
      emails = r.emails;
      total = r.total;
      error = null;
      if (search == null && mailboxId != null) await cache.saveList(mailboxId!, emails);
    } on NotLoggedIn {
      await logout();
    } catch (e) {
      if (gen == _generation) error = friendlyError(e);
    } finally {
      if (gen == _generation) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMore() async {
    if (loadingMore || !hasMore) return;
    loadingMore = true;
    notifyListeners();
    try {
      final r = await client.query(mailboxId: mailboxId, position: emails.length);
      final ids = emails.map((e) => e.id).toSet();
      emails = [...emails, ...r.emails.where((e) => !ids.contains(e.id))];
      total = r.total;
    } catch (e) {
      error = friendlyError(e);
    } finally {
      loadingMore = false;
      notifyListeners();
    }
  }

  Future<void> selectMailbox(String id) async {
    mailboxId = id;
    search = null;
    emails = await cache.list(id) ?? [];
    total = emails.length;
    notifyListeners();
    await refresh();
  }

  Future<void> runSearch(String? text) async {
    search = (text == null || text.trim().isEmpty) ? null : text.trim();
    emails = [];
    notifyListeners();
    await refresh();
  }

  // ---------------------------------------------------------------- ações
  /// As ações valem para a conversa inteira, como no restante do app.
  Future<List<String>> _idsOf(Iterable<EmailSummary> items) =>
      client.threadEmailIds(items.map((e) => e.threadId).toSet());

  Future<String?> _act(Future<void> Function() fn) async {
    try {
      await fn();
      return null;
    } catch (e) {
      await refresh(quiet: true);
      return friendlyError(e);
    }
  }

  void _removeLocal(Iterable<EmailSummary> items) {
    final ids = items.map((e) => e.threadId).toSet();
    emails = emails.where((e) => !ids.contains(e.threadId)).toList();
    total = (total - items.length).clamp(0, 1 << 30);
    notifyListeners();
  }

  void _patchLocal(Iterable<EmailSummary> items, EmailSummary Function(EmailSummary) f) {
    final ids = items.map((e) => e.id).toSet();
    emails = [for (final e in emails) ids.contains(e.id) ? f(e) : e];
    notifyListeners();
  }

  Future<String?> moveTo(Iterable<EmailSummary> items, String targetId) {
    final list = items.toList();
    _removeLocal(list);
    return _act(() async => client.move(await _idsOf(list), targetId));
  }

  Future<String?> archive(Iterable<EmailSummary> items) {
    final target = role('archive');
    if (target == null) return Future.value('Não há pasta de arquivo nesta conta.');
    return moveTo(items, target.id);
  }

  /// Na Lixeira (ou no Spam), apaga de vez; fora dela, move para a Lixeira.
  Future<String?> trash(Iterable<EmailSummary> items) {
    final list = items.toList();
    final r = current?.role;
    if (r == 'trash' || r == 'junk') {
      _removeLocal(list);
      return _act(() async => client.destroy(await _idsOf(list)));
    }
    final target = role('trash');
    if (target == null) return Future.value('Não há Lixeira nesta conta.');
    return moveTo(list, target.id);
  }

  Future<String?> setSeen(Iterable<EmailSummary> items, bool seen) {
    final list = items.toList();
    _patchLocal(list, (e) => e.copyWith(keywords: {...e.keywords.where((k) => k != r'$seen'), if (seen) r'$seen'}));
    return _act(() async => client.markSeen(await _idsOf(list), seen));
  }

  Future<String?> setFlagged(Iterable<EmailSummary> items, bool flagged) {
    final list = items.toList();
    _patchLocal(list, (e) => e.copyWith(keywords: {...e.keywords.where((k) => k != r'$flagged'), if (flagged) r'$flagged'}));
    return _act(() async => client.setFlagged(list.map((e) => e.id), flagged));
  }

  Future<String?> createMailbox(String name) => _act(() async {
        await client.createMailbox(name);
        await refresh(full: true, quiet: true);
      });

  Future<String?> renameMailbox(String id, String name) => _act(() async {
        await client.renameMailbox(id, name);
        await refresh(full: true, quiet: true);
      });

  Future<String?> deleteMailbox(String id) => _act(() async {
        await client.deleteMailbox(id);
        if (mailboxId == id) mailboxId = role('inbox')?.id;
        await refresh(full: true, quiet: true);
      });

  Future<void> logout() async {
    await _push?.stop();
    _push = null;
    await auth.logout();
    await cache.clear();
    await cancelBackgroundCheck().catchError((_) {});
    loggedIn = false;
    mailboxes = [];
    emails = [];
    mailboxId = null;
    identities = [];
    search = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _push?.stop();
    super.dispose();
  }
}
