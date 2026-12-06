import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/theme.dart';
import '../../data/jmap/models.dart';
import '../mail_controller.dart';
import '../widgets/common.dart';
import '../widgets/html_view.dart';
import 'compose_screen.dart';

/// Leitura de uma conversa: as mensagens anteriores ficam recolhidas no topo
/// e a selecionada (por padrão, a mais recente) aparece inteira.
class MessageScreen extends ConsumerStatefulWidget {
  final EmailSummary summary;
  const MessageScreen({super.key, required this.summary});
  @override
  ConsumerState<MessageScreen> createState() => _MessageScreenState();
}

class _MessageScreenState extends ConsumerState<MessageScreen> {
  List<EmailFull>? _thread;
  int _open = 0;
  String? _error;
  bool _loadRemote = false;
  bool _showOlder = false;
  final Map<String, Map<String, String>> _inline = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final mail = ref.read(mailProvider);
    try {
      final t = await mail.client.thread(widget.summary.threadId);
      if (!mounted) return;
      setState(() {
        _thread = t;
        _open = t.isEmpty ? 0 : t.length - 1;
        _error = null;
      });
      final unread = t.where((e) => !e.summary.seen).map((e) => e.summary).toList();
      if (unread.isNotEmpty) await mail.setSeen([widget.summary], true);
      if (t.isNotEmpty) await _loadInline(t[_open]);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
  }

  /// Imagens embutidas (cid:) vêm do próprio servidor: baixa e converte em
  /// data: URI, já que a WebView não carrega nada externo.
  Future<void> _loadInline(EmailFull e) async {
    if (_inline.containsKey(e.summary.id)) return;
    final client = ref.read(mailProvider).client;
    final map = <String, String>{};
    for (final a in e.attachments.where((a) => a.cid != null && a.type.startsWith('image/') && a.size < 3 * 1024 * 1024)) {
      try {
        final bytes = await client.download(a);
        map[a.cid!] = 'data:${a.type};base64,${base64Encode(bytes)}';
      } catch (_) {}
    }
    if (mounted) setState(() => _inline[e.summary.id] = map);
  }

  Future<void> _openAttachment(Attachment a) async {
    final client = ref.read(mailProvider).client;
    showSnack(context, 'Baixando ${a.name}…');
    try {
      final bytes = await client.download(a);
      final dir = await getTemporaryDirectory();
      final safe = a.name.replaceAll(RegExp(r'[/\\]'), '_');
      final f = File('${dir.path}/$safe');
      await f.writeAsBytes(bytes, flush: true);
      final r = await OpenFilex.open(f.path, type: a.type);
      if (r.type != ResultType.done && mounted) showSnack(context, 'Nenhum app abre este tipo de arquivo.');
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e));
    }
  }

  void _compose(ComposeMode mode, EmailFull e) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => ComposeScreen(mode: mode, original: e)));
  }

  Future<void> _act(Future<String?> Function() fn, String ok, {bool close = true}) async {
    final err = await fn();
    if (!mounted) return;
    showSnack(context, err ?? ok);
    if (err == null && close) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final mail = ref.watch(mailProvider);
    final s = widget.summary;
    final t = _thread;
    final current = (t == null || t.isEmpty) ? null : t[_open];

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Arquivar',
            icon: const Icon(Icons.archive_outlined),
            onPressed: () => _act(() => mail.archive([s]), 'Arquivada'),
          ),
          IconButton(
            tooltip: 'Lixeira',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _act(() => mail.trash([s]), 'Movida para a Lixeira'),
          ),
          IconButton(
            tooltip: 'Marcar como não lida',
            icon: const Icon(Icons.mark_email_unread_outlined),
            onPressed: () => _act(() => mail.setSeen([s], false), 'Marcada como não lida'),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'spam') {
                final junk = mail.role('junk');
                if (junk != null) await _act(() => mail.moveTo([s], junk.id), 'Movida para o Spam');
              } else if (v == 'move') {
                final target = await showModalBottomSheet<Mailbox>(
                  context: context,
                  showDragHandle: true,
                  builder: (ctx) => ListView(shrinkWrap: true, children: [
                    for (final m in mail.mailboxes.where((m) => m.role != 'drafts'))
                      ListTile(title: Text(m.displayName), onTap: () => Navigator.pop(ctx, m)),
                  ]),
                );
                if (target != null) await _act(() => mail.moveTo([s], target.id), 'Movida para ${target.displayName}');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'move', child: Text('Mover para…')),
              PopupMenuItem(value: 'spam', child: Text('Marcar como spam')),
            ],
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_error!),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Tentar de novo')),
            ]))
          : current == null
              ? const Center(child: CircularProgressIndicator())
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(s.subject.isEmpty ? '(sem assunto)' : s.subject,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  if (t!.length > 1) _olderMessages(t),
                  _header(current),
                  if (current.attachments.any((a) => !a.isInline)) _attachments(current),
                  if (!_loadRemote && current.html != null && MessageHtml.hasRemoteContent(current.html!))
                    Container(
                      color: AraraColors.amber.withValues(alpha: 0.12),
                      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                      child: Row(children: [
                        const Icon(Icons.shield_outlined, size: 18, color: AraraColors.amber),
                        const SizedBox(width: 8),
                        const Expanded(
                            child: Text('Imagens externas bloqueadas para proteger sua privacidade.',
                                style: TextStyle(fontSize: 12))),
                        TextButton(onPressed: () => setState(() => _loadRemote = true), child: const Text('Carregar')),
                      ]),
                    ),
                  Expanded(
                    child: HtmlMessageView(
                      document: MessageHtml.build(
                        html: current.html,
                        text: current.text,
                        loadRemote: _loadRemote,
                        inlineImages: _inline[current.summary.id] ?? const {},
                      ),
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      child: Row(children: [
                        Expanded(
                            child: OutlinedButton.icon(
                                onPressed: () => _compose(ComposeMode.reply, current),
                                icon: const Icon(Icons.reply),
                                label: const Text('Responder'))),
                        const SizedBox(width: 8),
                        Expanded(
                            child: OutlinedButton.icon(
                                onPressed: () => _compose(ComposeMode.replyAll, current),
                                icon: const Icon(Icons.reply_all),
                                label: const Text('Todos'))),
                        const SizedBox(width: 8),
                        Expanded(
                            child: OutlinedButton.icon(
                                onPressed: () => _compose(ComposeMode.forward, current),
                                icon: const Icon(Icons.forward),
                                label: const Text('Encaminhar'))),
                      ]),
                    ),
                  ),
                ]),
    );
  }

  Widget _olderMessages(List<EmailFull> t) {
    final others = [for (var i = 0; i < t.length; i++) if (i != _open) i];
    return Column(children: [
      ListTile(
        dense: true,
        leading: const Icon(Icons.forum_outlined),
        title: Text('${t.length} mensagens nesta conversa'),
        trailing: Icon(_showOlder ? Icons.expand_less : Icons.expand_more),
        onTap: () => setState(() => _showOlder = !_showOlder),
      ),
      if (_showOlder)
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.3),
          child: ListView(shrinkWrap: true, children: [
            for (final i in others)
              ListTile(
                dense: true,
                leading: InitialsAvatar(t[i].summary.from.isEmpty ? '?' : t[i].summary.from.first.display, radius: 14),
                title: Text(t[i].summary.from.isEmpty ? '' : t[i].summary.from.first.display,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(t[i].summary.preview, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Text(shortDate(t[i].summary.receivedAt), style: const TextStyle(fontSize: 11)),
                onTap: () {
                  setState(() {
                    _open = i;
                    _showOlder = false;
                    _loadRemote = false;
                  });
                  _loadInline(t[i]);
                },
              ),
          ]),
        ),
      const Divider(),
    ]);
  }

  Widget _header(EmailFull e) {
    final from = e.summary.from.isEmpty ? null : e.summary.from.first;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    String list(List<EmailAddress> a) => a.map((x) => x.display).join(', ');
    return ExpansionTile(
      leading: InitialsAvatar(from?.display ?? '?'),
      title: Text(from?.display ?? '(sem remetente)', style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('para ${list(e.summary.to)}', maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(shortDate(e.summary.receivedAt), style: TextStyle(fontSize: 12, color: muted)),
      childrenPadding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText('De: ${from?.name ?? ''} <${from?.email ?? ''}>', style: TextStyle(fontSize: 12, color: muted)),
        SelectableText('Para: ${e.summary.to.map((a) => a.email).join(', ')}', style: TextStyle(fontSize: 12, color: muted)),
        if (e.cc.isNotEmpty)
          SelectableText('Cc: ${e.cc.map((a) => a.email).join(', ')}', style: TextStyle(fontSize: 12, color: muted)),
        Text(longDate(e.summary.receivedAt), style: TextStyle(fontSize: 12, color: muted)),
      ],
    );
  }

  Widget _attachments(EmailFull e) {
    return SizedBox(
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          for (final a in e.attachments.where((a) => !a.isInline))
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: Icon(_fileIcon(a.type), size: 18),
                label: Text('${a.name} · ${humanSize(a.size)}', overflow: TextOverflow.ellipsis),
                onPressed: () => _openAttachment(a),
              ),
            ),
        ],
      ),
    );
  }

  IconData _fileIcon(String type) {
    if (type.startsWith('image/')) return Icons.image_outlined;
    if (type == 'application/pdf') return Icons.picture_as_pdf_outlined;
    if (type.startsWith('audio/')) return Icons.audio_file_outlined;
    if (type.startsWith('video/')) return Icons.video_file_outlined;
    return Icons.insert_drive_file_outlined;
  }
}
