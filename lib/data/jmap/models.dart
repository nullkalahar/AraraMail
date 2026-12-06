/// Modelos do JMAP Mail (RFC 8621), só com os campos que o app usa.
library;

class EmailAddress {
  final String? name;
  final String email;
  const EmailAddress(this.email, {this.name});

  String get display => (name != null && name!.trim().isNotEmpty) ? name!.trim() : email;

  factory EmailAddress.fromJson(Map<String, dynamic> j) =>
      EmailAddress((j['email'] as String?) ?? '', name: j['name'] as String?);

  Map<String, dynamic> toJson() => {if (name != null && name!.isNotEmpty) 'name': name, 'email': email};

  /// `"Nome <a@b>, c@d"` → lista de endereços.
  static List<EmailAddress> parseList(String text) {
    final out = <EmailAddress>[];
    for (final raw in text.split(RegExp(r'[,;]'))) {
      final s = raw.trim();
      if (s.isEmpty) continue;
      final m = RegExp(r'^(.*)<([^>]+)>$').firstMatch(s);
      if (m != null) {
        final n = m.group(1)!.trim().replaceAll('"', '');
        out.add(EmailAddress(m.group(2)!.trim(), name: n.isEmpty ? null : n));
      } else {
        out.add(EmailAddress(s));
      }
    }
    return out;
  }

  static bool isValid(String email) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
}

List<EmailAddress> _addrs(dynamic v) =>
    (v as List?)?.map((e) => EmailAddress.fromJson(e as Map<String, dynamic>)).toList() ?? const [];

class Mailbox {
  final String id;
  final String name;
  final String? parentId;
  final String? role;
  final int sortOrder;
  final int totalEmails;
  final int unreadEmails;
  final int unreadThreads;

  const Mailbox({
    required this.id,
    required this.name,
    this.parentId,
    this.role,
    this.sortOrder = 0,
    this.totalEmails = 0,
    this.unreadEmails = 0,
    this.unreadThreads = 0,
  });

  factory Mailbox.fromJson(Map<String, dynamic> j) => Mailbox(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? '',
        parentId: j['parentId'] as String?,
        role: j['role'] as String?,
        sortOrder: (j['sortOrder'] as num?)?.toInt() ?? 0,
        totalEmails: (j['totalEmails'] as num?)?.toInt() ?? 0,
        unreadEmails: (j['unreadEmails'] as num?)?.toInt() ?? 0,
        unreadThreads: (j['unreadThreads'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'parentId': parentId,
        'role': role,
        'sortOrder': sortOrder,
        'totalEmails': totalEmails,
        'unreadEmails': unreadEmails,
        'unreadThreads': unreadThreads,
      };

  /// Nome em português para as pastas do sistema.
  String get displayName => switch (role) {
        'inbox' => 'Caixa de entrada',
        'drafts' => 'Rascunhos',
        'sent' => 'Enviados',
        'trash' => 'Lixeira',
        'junk' => 'Spam',
        'archive' => 'Arquivo',
        _ => name,
      };

  /// Ordem das pastas do sistema na gaveta.
  int get roleOrder => switch (role) {
        'inbox' => 0,
        'drafts' => 1,
        'sent' => 2,
        'archive' => 3,
        'junk' => 4,
        'trash' => 5,
        _ => 10,
      };
}

class Attachment {
  final String? partId;
  final String blobId;
  final String name;
  final String type;
  final int size;
  final String? cid;
  final String? disposition;

  const Attachment(
      {this.partId,
      required this.blobId,
      required this.name,
      required this.type,
      required this.size,
      this.cid,
      this.disposition});

  factory Attachment.fromJson(Map<String, dynamic> j) => Attachment(
        partId: j['partId'] as String?,
        blobId: j['blobId'] as String,
        name: (j['name'] as String?) ?? 'anexo',
        type: (j['type'] as String?) ?? 'application/octet-stream',
        size: (j['size'] as num?)?.toInt() ?? 0,
        cid: (j['cid'] as String?)?.replaceAll(RegExp(r'[<>]'), ''),
        disposition: j['disposition'] as String?,
      );

  Map<String, dynamic> toJson() => {'blobId': blobId, 'name': name, 'type': type, 'size': size};

  bool get isInline => disposition == 'inline' && cid != null;
}

/// Mensagem na lista (sem corpo).
class EmailSummary {
  final String id;
  final String threadId;
  final Set<String> mailboxIds;
  final Set<String> keywords;
  final List<EmailAddress> from;
  final List<EmailAddress> to;
  final String subject;
  final DateTime receivedAt;
  final String preview;
  final bool hasAttachment;

  const EmailSummary({
    required this.id,
    required this.threadId,
    required this.mailboxIds,
    required this.keywords,
    required this.from,
    required this.to,
    required this.subject,
    required this.receivedAt,
    required this.preview,
    required this.hasAttachment,
  });

  bool get seen => keywords.contains(r'$seen');
  bool get flagged => keywords.contains(r'$flagged');
  bool get draft => keywords.contains(r'$draft');

  factory EmailSummary.fromJson(Map<String, dynamic> j) => EmailSummary(
        id: j['id'] as String,
        threadId: (j['threadId'] as String?) ?? j['id'] as String,
        mailboxIds: ((j['mailboxIds'] as Map?) ?? {}).keys.cast<String>().toSet(),
        keywords: ((j['keywords'] as Map?) ?? {}).keys.cast<String>().toSet(),
        from: _addrs(j['from']),
        to: _addrs(j['to']),
        subject: (j['subject'] as String?) ?? '',
        receivedAt: DateTime.tryParse((j['receivedAt'] as String?) ?? '')?.toLocal() ?? DateTime.now(),
        preview: (j['preview'] as String?) ?? '',
        hasAttachment: (j['hasAttachment'] as bool?) ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'threadId': threadId,
        'mailboxIds': {for (final m in mailboxIds) m: true},
        'keywords': {for (final k in keywords) k: true},
        'from': from.map((e) => e.toJson()).toList(),
        'to': to.map((e) => e.toJson()).toList(),
        'subject': subject,
        'receivedAt': receivedAt.toUtc().toIso8601String(),
        'preview': preview,
        'hasAttachment': hasAttachment,
      };

  EmailSummary copyWith({Set<String>? keywords, Set<String>? mailboxIds}) => EmailSummary(
        id: id,
        threadId: threadId,
        mailboxIds: mailboxIds ?? this.mailboxIds,
        keywords: keywords ?? this.keywords,
        from: from,
        to: to,
        subject: subject,
        receivedAt: receivedAt,
        preview: preview,
        hasAttachment: hasAttachment,
      );

  static const properties = [
    'id',
    'threadId',
    'mailboxIds',
    'keywords',
    'from',
    'to',
    'subject',
    'receivedAt',
    'preview',
    'hasAttachment',
  ];
}

/// Mensagem completa, para leitura.
class EmailFull {
  final EmailSummary summary;
  final List<EmailAddress> cc;
  final List<EmailAddress> bcc;
  final List<EmailAddress> replyTo;
  final String? messageId;
  final List<String> references;
  final String? html;
  final String? text;
  final List<Attachment> attachments;

  const EmailFull({
    required this.summary,
    this.cc = const [],
    this.bcc = const [],
    this.replyTo = const [],
    this.messageId,
    this.references = const [],
    this.html,
    this.text,
    this.attachments = const [],
  });

  factory EmailFull.fromJson(Map<String, dynamic> j) {
    final values = (j['bodyValues'] as Map?)?.cast<String, dynamic>() ?? {};
    String? join(String key) {
      final parts = (j[key] as List?) ?? const [];
      final buf = StringBuffer();
      for (final p in parts) {
        final id = (p as Map)['partId'];
        final v = values[id];
        if (v is Map && v['value'] is String) buf.write(v['value']);
      }
      return buf.isEmpty ? null : buf.toString();
    }

    final htmlParts = (j['htmlBody'] as List?) ?? const [];
    final hasHtml = htmlParts.any((p) => (p as Map)['type'] == 'text/html');
    return EmailFull(
      summary: EmailSummary.fromJson(j),
      cc: _addrs(j['cc']),
      bcc: _addrs(j['bcc']),
      replyTo: _addrs(j['replyTo']),
      messageId: ((j['messageId'] as List?)?.isNotEmpty ?? false) ? (j['messageId'] as List).first as String : null,
      references: ((j['references'] as List?) ?? const []).cast<String>(),
      html: hasHtml ? join('htmlBody') : null,
      text: join('textBody'),
      attachments: ((j['attachments'] as List?) ?? const [])
          .map((e) => Attachment.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  static const properties = [
    ...EmailSummary.properties,
    'cc',
    'bcc',
    'replyTo',
    'messageId',
    'references',
    'htmlBody',
    'textBody',
    'bodyValues',
    'attachments',
  ];
}

class Identity {
  final String id;
  final String name;
  final String email;
  final String textSignature;
  const Identity(this.id, this.name, this.email, this.textSignature);

  factory Identity.fromJson(Map<String, dynamic> j) => Identity(
        j['id'] as String,
        (j['name'] as String?) ?? '',
        (j['email'] as String?) ?? '',
        (j['textSignature'] as String?) ?? '',
      );

  EmailAddress get address => EmailAddress(email, name: name.isEmpty ? null : name);
}

class Quota {
  final int used;
  final int? limit;
  const Quota(this.used, this.limit);
}

class VacationResponse {
  final bool enabled;
  final String subject;
  final String text;
  const VacationResponse(this.enabled, this.subject, this.text);
}

/// Pedido de envio.
class OutgoingEmail {
  final Identity from;
  final List<EmailAddress> to;
  final List<EmailAddress> cc;
  final List<EmailAddress> bcc;
  final String subject;
  final String text;
  final List<Attachment> attachments;
  final String? inReplyTo;
  final List<String> references;

  const OutgoingEmail({
    required this.from,
    required this.to,
    this.cc = const [],
    this.bcc = const [],
    required this.subject,
    required this.text,
    this.attachments = const [],
    this.inReplyTo,
    this.references = const [],
  });

  Map<String, dynamic> toCreate(String draftsId, {bool draft = false}) => {
        'mailboxIds': {draftsId: true},
        'keywords': {r'$draft': true, r'$seen': true},
        'from': [from.address.toJson()],
        'to': to.map((e) => e.toJson()).toList(),
        if (cc.isNotEmpty) 'cc': cc.map((e) => e.toJson()).toList(),
        if (bcc.isNotEmpty) 'bcc': bcc.map((e) => e.toJson()).toList(),
        'subject': subject,
        if (inReplyTo != null) 'inReplyTo': [inReplyTo],
        if (references.isNotEmpty) 'references': references,
        'bodyValues': {
          'body': {'value': text}
        },
        'textBody': [
          {'partId': 'body', 'type': 'text/plain'}
        ],
        if (attachments.isNotEmpty) 'attachments': attachments.map((a) => a.toJson()).toList(),
      };
}
