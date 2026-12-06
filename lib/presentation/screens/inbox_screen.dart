import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/jmap/models.dart';
import '../../data/settings.dart';
import '../mail_controller.dart';
import '../widgets/common.dart';
import 'compose_screen.dart';
import 'message_screen.dart';
import 'settings_screen.dart';

class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});
  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  final _selected = <String, EmailSummary>{};
  final _scroll = ScrollController();
  bool _searching = false;
  final _searchCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
        ref.read(mailProvider).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  void _report(String? err, [String? ok]) {
    if (!mounted) return;
    if (err != null) {
      showSnack(context, err);
    } else if (ok != null) {
      showSnack(context, ok);
    }
  }

  Future<void> _swipe(SwipeAction a, EmailSummary e) async {
    final mail = ref.read(mailProvider);
    switch (a) {
      case SwipeAction.archive:
        _report(await mail.archive([e]), 'Arquivada');
      case SwipeAction.trash:
        _report(await mail.trash([e]), 'Movida para a Lixeira');
      case SwipeAction.read:
        _report(await mail.setSeen([e], !e.seen));
      case SwipeAction.star:
        _report(await mail.setFlagged([e], !e.flagged));
      case SwipeAction.none:
        break;
    }
  }

  /// Arquivar e apagar removem da lista; ler e estrela só mudam a linha.
  bool _removes(SwipeAction a) => a == SwipeAction.archive || a == SwipeAction.trash;

  Future<void> _moveSelected() async {
    final mail = ref.read(mailProvider);
    final target = await showModalBottomSheet<Mailbox>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Mover para', style: TextStyle(fontWeight: FontWeight.w700))),
          for (final m in mail.mailboxes.where((m) => m.id != mail.mailboxId && m.role != 'drafts'))
            ListTile(leading: Icon(_iconFor(m)), title: Text(m.displayName), onTap: () => Navigator.pop(ctx, m)),
        ],
      ),
    );
    if (target == null) return;
    final items = _selected.values.toList();
    setState(_selected.clear);
    _report(await mail.moveTo(items, target.id), 'Movidas para ${target.displayName}');
  }

  @override
  Widget build(BuildContext context) {
    final mail = ref.watch(mailProvider);
    final settings = ref.watch(settingsProvider).value;
    final selecting = _selected.isNotEmpty;
    final title = mail.search != null ? 'Busca: “${mail.search}”' : (mail.current?.displayName ?? 'Arara Mail');

    return PopScope(
      canPop: !selecting && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selecting) setState(_selected.clear);
        if (_searching) {
          setState(() => _searching = false);
          _searchCtl.clear();
          mail.runSearch(null);
        }
      },
      child: Scaffold(
        appBar: selecting
            ? AppBar(
                leading: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_selected.clear)),
                title: Text('${_selected.length}'),
                actions: [
                  IconButton(
                    tooltip: 'Marcar como lida',
                    icon: const Icon(Icons.mark_email_read_outlined),
                    onPressed: () async {
                      final items = _selected.values.toList();
                      setState(_selected.clear);
                      _report(await mail.setSeen(items, true));
                    },
                  ),
                  IconButton(
                    tooltip: 'Arquivar',
                    icon: const Icon(Icons.archive_outlined),
                    onPressed: () async {
                      final items = _selected.values.toList();
                      setState(_selected.clear);
                      _report(await mail.archive(items), 'Arquivadas');
                    },
                  ),
                  IconButton(
                    tooltip: 'Lixeira',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      final items = _selected.values.toList();
                      setState(_selected.clear);
                      _report(await mail.trash(items), 'Movidas para a Lixeira');
                    },
                  ),
                  IconButton(tooltip: 'Mover', icon: const Icon(Icons.drive_file_move_outline), onPressed: _moveSelected),
                ],
              )
            : _searching
                ? AppBar(
                    leading: IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () {
                        setState(() => _searching = false);
                        _searchCtl.clear();
                        mail.runSearch(null);
                      },
                    ),
                    title: TextField(
                      controller: _searchCtl,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(hintText: 'Buscar em todas as mensagens', border: InputBorder.none),
                      onSubmitted: mail.runSearch,
                    ),
                  )
                : AppBar(
                    title: Text(title, overflow: TextOverflow.ellipsis),
                    actions: [
                      IconButton(
                          tooltip: 'Buscar',
                          icon: const Icon(Icons.search),
                          onPressed: () => setState(() => _searching = true)),
                    ],
                  ),
        drawer: selecting || _searching ? null : const _MailDrawer(),
        floatingActionButton: selecting
            ? null
            : FloatingActionButton.extended(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ComposeScreen())),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Escrever'),
              ),
        body: Column(children: [
          if (mail.loading) const LinearProgressIndicator(minHeight: 2),
          if (mail.error != null)
            MaterialBanner(
              content: Text(mail.error!),
              leading: const Icon(Icons.cloud_off, color: AraraColors.amber),
              actions: [TextButton(onPressed: () => mail.refresh(full: true), child: const Text('Tentar de novo'))],
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => mail.refresh(full: true),
              child: mail.emails.isEmpty && !mail.loading
                  ? ListView(children: [
                      const SizedBox(height: 120),
                      Icon(Icons.inbox_outlined, size: 64, color: Theme.of(context).colorScheme.outline),
                      const SizedBox(height: 12),
                      Center(child: Text(mail.search != null ? 'Nada encontrado' : 'Nenhuma mensagem aqui')),
                    ])
                  : ListView.separated(
                      controller: _scroll,
                      itemCount: mail.emails.length + (mail.hasMore ? 1 : 0),
                      separatorBuilder: (_, _) => const Divider(indent: 72),
                      itemBuilder: (ctx, i) {
                        if (i >= mail.emails.length) {
                          return const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        final e = mail.emails[i];
                        final tile = _EmailTile(
                          email: e,
                          selected: _selected.containsKey(e.id),
                          sentFolder: mail.current?.role == 'sent' || mail.current?.role == 'drafts',
                          onTap: () {
                            if (selecting) {
                              setState(() => _selected.containsKey(e.id) ? _selected.remove(e.id) : _selected[e.id] = e);
                            } else if (e.draft && mail.current?.role == 'drafts') {
                              Navigator.push(context,
                                  MaterialPageRoute(builder: (_) => ComposeScreen.editDraft(e)));
                            } else {
                              Navigator.push(context, MaterialPageRoute(builder: (_) => MessageScreen(summary: e)));
                            }
                          },
                          onLongPress: () => setState(() => _selected[e.id] = e),
                          onStar: () async => _report(await mail.setFlagged([e], !e.flagged)),
                        );
                        if (selecting) return tile;
                        return Dismissible(
                          key: ValueKey('${e.id}-${e.keywords.length}'),
                          background: _SwipeBg(settings.swipeRight, Alignment.centerLeft),
                          secondaryBackground: _SwipeBg(settings.swipeLeft, Alignment.centerRight),
                          direction: DismissDirection.horizontal,
                          confirmDismiss: (dir) async {
                            final a = dir == DismissDirection.startToEnd ? settings.swipeRight : settings.swipeLeft;
                            if (a == SwipeAction.none) return false;
                            if (!_removes(a)) {
                              _swipe(a, e);
                              return false;
                            }
                            return true;
                          },
                          onDismissed: (dir) =>
                              _swipe(dir == DismissDirection.startToEnd ? settings.swipeRight : settings.swipeLeft, e),
                          child: tile,
                        );
                      },
                    ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _SwipeBg extends StatelessWidget {
  final SwipeAction action;
  final Alignment align;
  const _SwipeBg(this.action, this.align);
  @override
  Widget build(BuildContext context) {
    final color = switch (action) {
      SwipeAction.trash => AraraColors.rose,
      SwipeAction.archive => AraraColors.emerald,
      SwipeAction.star => AraraColors.amber,
      _ => AraraColors.blue,
    };
    return Container(
      color: color,
      alignment: align,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Icon(action.icon, color: Colors.white),
    );
  }
}

class _EmailTile extends StatelessWidget {
  final EmailSummary email;
  final bool selected;
  final bool sentFolder;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onStar;

  const _EmailTile({
    required this.email,
    required this.selected,
    required this.sentFolder,
    required this.onTap,
    required this.onLongPress,
    required this.onStar,
  });

  @override
  Widget build(BuildContext context) {
    final people = sentFolder ? email.to : email.from;
    final who = people.isEmpty ? '(sem remetente)' : people.map((a) => a.display).join(', ');
    final unread = !email.seen;
    final scheme = Theme.of(context).colorScheme;
    final weight = unread ? FontWeight.w700 : FontWeight.w400;
    return Material(
      color: selected ? scheme.primary.withValues(alpha: 0.15) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            selected
                ? CircleAvatar(radius: 20, backgroundColor: scheme.primary, child: const Icon(Icons.check, color: Colors.white))
                : InitialsAvatar(people.isEmpty ? '?' : people.first.display),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  if (unread)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: const BoxDecoration(color: AraraColors.cyan, shape: BoxShape.circle),
                    ),
                  Expanded(
                    child: Text(sentFolder ? 'Para: $who' : who,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: weight, fontSize: 15)),
                  ),
                  if (email.hasAttachment) Icon(Icons.attach_file, size: 16, color: scheme.outline),
                  const SizedBox(width: 4),
                  Text(shortDate(email.receivedAt),
                      style: TextStyle(fontSize: 12, color: unread ? scheme.primary : scheme.outline, fontWeight: weight)),
                ]),
                const SizedBox(height: 2),
                Text(email.subject.isEmpty ? '(sem assunto)' : email.subject,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: weight)),
                const SizedBox(height: 2),
                Text(email.preview,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
              ]),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onStar,
              icon: Icon(email.flagged ? Icons.star : Icons.star_border,
                  color: email.flagged ? AraraColors.amber : scheme.outline),
            ),
          ]),
        ),
      ),
    );
  }
}

IconData _iconFor(Mailbox m) => switch (m.role) {
      'inbox' => Icons.inbox_outlined,
      'drafts' => Icons.drafts_outlined,
      'sent' => Icons.send_outlined,
      'trash' => Icons.delete_outline,
      'junk' => Icons.report_gmailerrorred_outlined,
      'archive' => Icons.archive_outlined,
      _ => Icons.folder_outlined,
    };

class _MailDrawer extends ConsumerWidget {
  const _MailDrawer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mail = ref.watch(mailProvider);
    final system = mail.mailboxes.where((m) => m.role != null).toList();
    final folders = mail.mailboxes.where((m) => m.role == null).toList();

    Widget tile(Mailbox m) => ListTile(
          leading: Icon(_iconFor(m)),
          title: Text(m.displayName),
          selected: m.id == mail.mailboxId && mail.search == null,
          trailing: m.unreadThreads > 0 && m.role != 'sent' && m.role != 'trash'
              ? Text('${m.unreadThreads}', style: const TextStyle(fontWeight: FontWeight.w700))
              : null,
          onTap: () {
            Navigator.pop(context);
            mail.selectMailbox(m.id);
          },
          onLongPress: m.role != null
              ? null
              : () async {
                  final choice = await showModalBottomSheet<String>(
                    context: context,
                    builder: (ctx) => SafeArea(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        ListTile(
                            leading: const Icon(Icons.edit_outlined),
                            title: const Text('Renomear'),
                            onTap: () => Navigator.pop(ctx, 'rename')),
                        ListTile(
                            leading: const Icon(Icons.delete_outline),
                            title: const Text('Apagar pasta'),
                            onTap: () => Navigator.pop(ctx, 'delete')),
                      ]),
                    ),
                  );
                  if (!context.mounted) return;
                  String? err;
                  if (choice == 'rename') {
                    final name = await askText(context, title: 'Renomear pasta', initial: m.name);
                    if (name != null && name.isNotEmpty) err = await mail.renameMailbox(m.id, name);
                  } else if (choice == 'delete') {
                    if (await confirmDialog(context, 'Apagar “${m.name}”?',
                        'A pasta precisa estar vazia. As mensagens não são apagadas.',
                        confirm: 'Apagar')) {
                      err = await mail.deleteMailbox(m.id);
                    }
                  }
                  if (err != null && context.mounted) showSnack(context, err);
                },
        );

    return Drawer(
      child: SafeArea(
        child: ListView(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(children: [
              const AraraMailLogo(size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Arara Mail', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  Text(mail.username, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
            ]),
          ),
          const Divider(),
          ...system.map(tile),
          const Divider(),
          ListTile(
            title: const Text('Pastas', style: TextStyle(fontWeight: FontWeight.w700)),
            trailing: IconButton(
              tooltip: 'Nova pasta',
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: () async {
                final name = await askText(context, title: 'Nova pasta', hint: 'Nome', confirm: 'Criar');
                if (name == null || name.isEmpty) return;
                final err = await mail.createMailbox(name);
                if (err != null && context.mounted) showSnack(context, err);
              },
            ),
          ),
          ...folders.map(tile),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Configurações'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
            },
          ),
        ]),
      ),
    );
  }
}
