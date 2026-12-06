import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/jmap/models.dart';
import '../mail_controller.dart';
import '../widgets/common.dart';

enum ComposeMode { reply, replyAll, forward }

class ComposeScreen extends ConsumerStatefulWidget {
  final ComposeMode? mode;
  final EmailFull? original;
  final EmailSummary? draft;

  const ComposeScreen({super.key, this.mode, this.original}) : draft = null;
  const ComposeScreen.editDraft(EmailSummary this.draft, {super.key})
      : mode = null,
        original = null;

  @override
  ConsumerState<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends ConsumerState<ComposeScreen> {
  final _to = TextEditingController();
  final _cc = TextEditingController();
  final _bcc = TextEditingController();
  final _subject = TextEditingController();
  final _body = TextEditingController();
  final _attachments = <Attachment>[];
  Identity? _from;
  bool _showCc = false;
  bool _sending = false;
  bool _uploading = false;
  String? _draftId;
  String? _inReplyTo;
  List<String> _references = [];
  String _initialSnapshot = '';
  String _query = '';

  @override
  void initState() {
    super.initState();
    final mail = ref.read(mailProvider);
    _from = mail.identities.firstOrNull;
    _prefill();
    _to.addListener(() {
      final last = _to.text.split(RegExp(r'[,;]')).last.trim().toLowerCase();
      if (last != _query) setState(() => _query = last);
    });
  }

  String get _snapshot => [_to.text, _cc.text, _bcc.text, _subject.text, _body.text, _attachments.length].join('\u0000');

  String _signature() {
    final sig = _from?.textSignature.trim() ?? '';
    return sig.isEmpty ? '' : '\n\n-- \n$sig';
  }

  Future<void> _prefill() async {
    final o = widget.original;
    final me = ref.read(mailProvider).identities.map((i) => i.email.toLowerCase()).toSet();
    String fmt(List<EmailAddress> l) =>
        l.map((a) => a.name == null ? a.email : '${a.name} <${a.email}>').join(', ');

    if (widget.draft != null) {
      final full = await ref.read(mailProvider).client.email(widget.draft!.id);
      if (full != null && mounted) {
        setState(() {
          _draftId = full.summary.id;
          _to.text = fmt(full.summary.to);
          _cc.text = fmt(full.cc);
          _bcc.text = fmt(full.bcc);
          _showCc = full.cc.isNotEmpty || full.bcc.isNotEmpty;
          _subject.text = full.summary.subject;
          _body.text = full.text ?? '';
          _attachments.addAll(full.attachments);
        });
      }
    } else if (o != null) {
      final s = o.summary;
      final who = s.from.isEmpty ? '' : s.from.first.display;
      final quoted = (o.text ?? '').split('\n').map((l) => '> $l').join('\n');
      final header = 'Em ${longDate(s.receivedAt)}, $who escreveu:';
      _inReplyTo = o.messageId;
      _references = [...o.references, if (o.messageId != null) o.messageId!];
      switch (widget.mode!) {
        case ComposeMode.reply:
        case ComposeMode.replyAll:
          final target = o.replyTo.isNotEmpty ? o.replyTo : s.from;
          _to.text = fmt(target);
          if (widget.mode == ComposeMode.replyAll) {
            final others = [...s.to, ...o.cc]
                .where((a) => !me.contains(a.email.toLowerCase()) && !target.any((t) => t.email == a.email))
                .toList();
            _cc.text = fmt(others);
            _showCc = others.isNotEmpty;
          }
          _subject.text = s.subject.toLowerCase().startsWith('re:') ? s.subject : 'Re: ${s.subject}';
          _body.text = '${_signature()}\n\n$header\n$quoted';
        case ComposeMode.forward:
          _inReplyTo = null;
          _subject.text = s.subject.toLowerCase().startsWith('enc:') ? s.subject : 'Enc: ${s.subject}';
          _body.text = '${_signature()}\n\n---------- Mensagem encaminhada ----------\n'
              'De: $who <${s.from.isEmpty ? '' : s.from.first.email}>\n'
              'Data: ${longDate(s.receivedAt)}\n'
              'Assunto: ${s.subject}\n'
              'Para: ${fmt(s.to)}\n\n${o.text ?? ''}';
          _attachments.addAll(o.attachments.where((a) => !a.isInline));
      }
    } else {
      _body.text = _signature();
    }
    _initialSnapshot = _snapshot;
    if (mounted) setState(() {});
  }

  OutgoingEmail? _build({required bool validate}) {
    final from = _from;
    if (from == null) {
      if (validate) showSnack(context, 'Nenhuma identidade de envio na conta.');
      return null;
    }
    final to = EmailAddress.parseList(_to.text);
    final cc = EmailAddress.parseList(_cc.text);
    final bcc = EmailAddress.parseList(_bcc.text);
    if (validate) {
      if (to.isEmpty && cc.isEmpty && bcc.isEmpty) {
        showSnack(context, 'Informe ao menos um destinatário.');
        return null;
      }
      final bad = [...to, ...cc, ...bcc].where((a) => !EmailAddress.isValid(a.email)).toList();
      if (bad.isNotEmpty) {
        showSnack(context, 'Endereço inválido: ${bad.first.email}');
        return null;
      }
    }
    return OutgoingEmail(
      from: from,
      to: to,
      cc: cc,
      bcc: bcc,
      subject: _subject.text.trim(),
      text: _body.text,
      attachments: List.of(_attachments),
      inReplyTo: _inReplyTo,
      references: _references,
    );
  }

  Future<void> _send() async {
    final email = _build(validate: true);
    if (email == null) return;
    final mail = ref.read(mailProvider);
    final drafts = mail.role('drafts');
    final sent = mail.role('sent');
    if (drafts == null || sent == null) {
      showSnack(context, 'A conta não tem as pastas Rascunhos e Enviados.');
      return;
    }
    if (email.subject.isEmpty &&
        !await confirmDialog(context, 'Enviar sem assunto?', 'A mensagem não tem assunto.', confirm: 'Enviar')) {
      return;
    }
    setState(() => _sending = true);
    try {
      await mail.client.send(email, draftsId: drafts.id, sentId: sent.id, replaceDraftId: _draftId);
      if (!mounted) return;
      showSnack(context, 'Mensagem enviada');
      _initialSnapshot = _snapshot;
      Navigator.pop(context);
      mail.refresh(full: true, quiet: true);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Ao sair com alterações, salva em Rascunhos.
  Future<bool> _saveDraftIfNeeded() async {
    if (_snapshot == _initialSnapshot) return true;
    final email = _build(validate: false);
    final mail = ref.read(mailProvider);
    final drafts = mail.role('drafts');
    if (email == null || drafts == null) return true;
    try {
      _draftId = await mail.client.saveDraft(email, draftsId: drafts.id, replaceDraftId: _draftId);
      _initialSnapshot = _snapshot;
      if (mounted) showSnack(context, 'Rascunho salvo');
      mail.refresh(full: true, quiet: true);
      return true;
    } catch (e) {
      if (!mounted) return true;
      return confirmDialog(context, 'Rascunho não salvo', '${friendlyError(e)}\nSair mesmo assim?', confirm: 'Sair');
    }
  }

  Future<void> _attach() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    final client = ref.read(mailProvider).client;
    setState(() => _uploading = true);
    try {
      for (final f in files) {
        final path = f.path;
        if (path == null) continue;
        final bytes = await File(path).readAsBytes();
        if (bytes.length > 25 * 1024 * 1024) {
          if (mounted) showSnack(context, '${f.name} passa de 25 MB.');
          continue;
        }
        final a = await client.upload(bytes, f.name, _mime(f.name));
        setState(() => _attachments.add(a));
      }
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  String _mime(String name) => switch (p.extension(name).toLowerCase()) {
        '.pdf' => 'application/pdf',
        '.jpg' || '.jpeg' => 'image/jpeg',
        '.png' => 'image/png',
        '.gif' => 'image/gif',
        '.webp' => 'image/webp',
        '.txt' => 'text/plain',
        '.zip' => 'application/zip',
        '.doc' => 'application/msword',
        '.docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        '.xls' => 'application/vnd.ms-excel',
        '.xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        '.mp3' => 'audio/mpeg',
        '.mp4' => 'video/mp4',
        _ => 'application/octet-stream',
      };

  void _pickSuggestion(EmailAddress a) {
    final parts = _to.text.split(RegExp(r'[,;]'));
    parts.removeLast();
    final value = a.name == null ? a.email : '${a.name} <${a.email}>';
    _to.text = '${[...parts.map((s) => s.trim()).where((s) => s.isNotEmpty), value].join(', ')}, ';
    _to.selection = TextSelection.collapsed(offset: _to.text.length);
  }

  @override
  Widget build(BuildContext context) {
    final mail = ref.watch(mailProvider);
    final suggestions = _query.length < 2
        ? const <EmailAddress>[]
        : mail.knownAddresses
            .where((a) => a.email.toLowerCase().contains(_query) || (a.name?.toLowerCase().contains(_query) ?? false))
            .take(5)
            .toList();
    final title = switch (widget.mode) {
      ComposeMode.reply || ComposeMode.replyAll => 'Responder',
      ComposeMode.forward => 'Encaminhar',
      null => widget.draft != null ? 'Rascunho' : 'Nova mensagem',
    };

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _saveDraftIfNeeded() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
            IconButton(
              tooltip: 'Anexar',
              onPressed: _uploading || _sending ? null : _attach,
              icon: const Icon(Icons.attach_file),
            ),
            IconButton(
              tooltip: 'Enviar',
              onPressed: _sending || _uploading ? null : _send,
              icon: _sending
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send),
            ),
          ],
        ),
        body: ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          if (mail.identities.length > 1)
            DropdownButtonFormField<Identity>(
              initialValue: _from,
              decoration: const InputDecoration(labelText: 'De'),
              items: [
                for (final i in mail.identities)
                  DropdownMenuItem(value: i, child: Text(i.name.isEmpty ? i.email : '${i.name} <${i.email}>')),
              ],
              onChanged: (v) => setState(() => _from = v),
            )
          else
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('De: ${_from?.email ?? '—'}'),
            ),
          TextField(
            controller: _to,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: 'Para',
              suffixIcon: IconButton(
                icon: Icon(_showCc ? Icons.expand_less : Icons.expand_more),
                tooltip: 'Cc e Cco',
                onPressed: () => setState(() => _showCc = !_showCc),
              ),
            ),
          ),
          if (suggestions.isNotEmpty)
            Wrap(spacing: 6, children: [
              for (final a in suggestions)
                ActionChip(label: Text(a.name == null ? a.email : '${a.name} · ${a.email}'), onPressed: () => _pickSuggestion(a)),
            ]),
          if (_showCc) ...[
            TextField(controller: _cc, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Cc')),
            TextField(controller: _bcc, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Cco')),
          ],
          TextField(controller: _subject, decoration: const InputDecoration(labelText: 'Assunto')),
          if (_attachments.isNotEmpty || _uploading)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final a in _attachments)
                  InputChip(
                    avatar: const Icon(Icons.attach_file, size: 16),
                    label: Text('${a.name} · ${humanSize(a.size)}'),
                    onDeleted: () => setState(() => _attachments.remove(a)),
                  ),
                if (_uploading) const Chip(label: Text('Enviando anexo…')),
              ]),
            ),
          TextField(
            controller: _body,
            maxLines: null,
            minLines: 12,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              hintText: 'Escreva sua mensagem',
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
          ),
        ]),
      ),
    );
  }
}
