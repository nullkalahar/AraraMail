import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/config.dart';
import '../auth/auth_service.dart';
import 'models.dart';

class JmapException implements Exception {
  final String type;
  final String? description;
  JmapException(this.type, [this.description]);
  @override
  String toString() => description ?? type;
}

class NotLoggedIn implements Exception {}

const _core = 'urn:ietf:params:jmap:core';
const _mail = 'urn:ietf:params:jmap:mail';
const _submission = 'urn:ietf:params:jmap:submission';
const _quota = 'urn:ietf:params:jmap:quota';
const _vacation = 'urn:ietf:params:jmap:vacationresponse';
const wsCapability = 'urn:ietf:params:jmap:websocket';

/// Sessão JMAP (RFC 8620 §2).
class JmapSession {
  final String username;
  final String accountId;
  final String apiUrl;
  final String downloadUrl;
  final String uploadUrl;
  final String? webSocketUrl;
  final Set<String> capabilities;

  JmapSession(this.username, this.accountId, this.apiUrl, this.downloadUrl, this.uploadUrl,
      this.webSocketUrl, this.capabilities);

  factory JmapSession.fromJson(Map<String, dynamic> j) {
    final caps = (j['capabilities'] as Map).cast<String, dynamic>();
    final primary = (j['primaryAccounts'] as Map?)?.cast<String, dynamic>() ?? {};
    final account = primary[_mail] as String?;
    if (account == null) throw JmapException('noMailAccount', 'Esta conta não tem caixa de e-mail.');
    final ws = caps[wsCapability];
    return JmapSession(
      (j['username'] as String?) ?? '',
      account,
      j['apiUrl'] as String,
      j['downloadUrl'] as String,
      j['uploadUrl'] as String,
      ws is Map ? ws['url'] as String? : null,
      caps.keys.toSet(),
    );
  }
}

/// Uma chamada de método e o id dela no lote.
class Call {
  final String name;
  final Map<String, dynamic> args;
  final String id;
  Call(this.name, this.args, this.id);
  List<dynamic> toJson() => [name, args, id];
}

/// Cliente JMAP enxuto para o Stalwart. Cada método é uma requisição só,
/// com referências de resultado (`#ids`) quando há várias etapas.
class JmapClient {
  final AuthService auth;
  final Dio _dio;
  JmapSession? _session;

  JmapClient(this.auth, {Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
            ));

  JmapSession? get session => _session;

  Future<Options> _authOptions({String? contentType, ResponseType? responseType}) async {
    final t = await auth.validTokens();
    if (t == null) throw NotLoggedIn();
    return Options(
      headers: {'Authorization': 'Bearer ${t.accessToken}'},
      contentType: contentType,
      responseType: responseType,
    );
  }

  /// Faz a chamada; num 401, renova o token uma vez e repete.
  Future<Response<T>> _send<T>(Future<Response<T>> Function(Options o) fn,
      {String? contentType, ResponseType? responseType}) async {
    try {
      return await fn(await _authOptions(contentType: contentType, responseType: responseType));
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) rethrow;
      final t = await auth.validTokens(forceRefresh: true);
      if (t == null) throw NotLoggedIn();
      return fn(await _authOptions(contentType: contentType, responseType: responseType));
    }
  }

  Future<JmapSession> ensureSession({bool refresh = false}) async {
    if (_session != null && !refresh) return _session!;
    final r = await _send<Map<String, dynamic>>((o) => _dio.get(AppConfig.sessionUrl, options: o));
    return _session = JmapSession.fromJson(r.data!);
  }

  /// Executa um lote de chamadas e devolve os argumentos de cada resposta,
  /// pela ordem. Um erro de método vira [JmapException].
  Future<List<Map<String, dynamic>>> call(List<Call> calls, {List<String> using = const [_core, _mail]}) async {
    final s = await ensureSession();
    final body = {'using': using, 'methodCalls': calls.map((c) => c.toJson()).toList()};
    final r = await _send<Map<String, dynamic>>(
        (o) => _dio.post(s.apiUrl, data: jsonEncode(body), options: o),
        contentType: 'application/json');
    final out = <Map<String, dynamic>>[];
    for (final resp in (r.data!['methodResponses'] as List)) {
      final name = resp[0] as String;
      final args = (resp[1] as Map).cast<String, dynamic>();
      if (name == 'error') {
        throw JmapException(args['type'] as String? ?? 'serverFail', args['description'] as String?);
      }
      out.add(args);
    }
    return out;
  }

  String get _acc => _session!.accountId;

  // ---------------------------------------------------------------- pastas
  Future<List<Mailbox>> mailboxes() async {
    await ensureSession();
    final r = await call([Call('Mailbox/get', {'accountId': _acc, 'ids': null}, 'm')]);
    final list = (r[0]['list'] as List).map((e) => Mailbox.fromJson(e as Map<String, dynamic>)).toList();
    list.sort((a, b) {
      final c = a.roleOrder.compareTo(b.roleOrder);
      if (c != 0) return c;
      final s = a.sortOrder.compareTo(b.sortOrder);
      return s != 0 ? s : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  Future<String> createMailbox(String name, {String? parentId}) async {
    await ensureSession();
    final r = await call([
      Call('Mailbox/set', {
        'accountId': _acc,
        'create': {
          'n': {'name': name, 'parentId': parentId}
        }
      }, 's')
    ]);
    final created = (r[0]['created'] as Map?)?['n'];
    if (created == null) throw _setError(r[0], 'n');
    return created['id'] as String;
  }

  Future<void> renameMailbox(String id, String name) async {
    await ensureSession();
    final r = await call([
      Call('Mailbox/set', {
        'accountId': _acc,
        'update': {
          id: {'name': name}
        }
      }, 's')
    ]);
    if ((r[0]['notUpdated'] as Map?)?.containsKey(id) ?? false) throw _setError(r[0], id, 'notUpdated');
  }

  Future<void> deleteMailbox(String id) async {
    await ensureSession();
    final r = await call([
      Call('Mailbox/set', {
        'accountId': _acc,
        'destroy': [id],
        'onDestroyRemoveEmails': false,
      }, 's')
    ]);
    if ((r[0]['notDestroyed'] as Map?)?.containsKey(id) ?? false) throw _setError(r[0], id, 'notDestroyed');
  }

  JmapException _setError(Map<String, dynamic> resp, String id, [String key = 'notCreated']) {
    final e = (resp[key] as Map?)?[id] as Map?;
    return JmapException((e?['type'] as String?) ?? 'serverFail', e?['description'] as String?);
  }

  // ------------------------------------------------------------- mensagens
  /// Lista uma pasta (ou uma busca), agrupada por conversa.
  Future<({List<EmailSummary> emails, int total})> query({
    String? mailboxId,
    String? text,
    int position = 0,
    int limit = 40,
    bool collapseThreads = true,
  }) async {
    await ensureSession();
    final filter = <String, dynamic>{
      'inMailbox': ?mailboxId,
      if (text != null && text.trim().isNotEmpty) 'text': text.trim(),
    };
    final r = await call([
      Call('Email/query', {
        'accountId': _acc,
        'filter': filter.isEmpty ? null : filter,
        'sort': [
          {'property': 'receivedAt', 'isAscending': false}
        ],
        'collapseThreads': collapseThreads,
        'position': position,
        'limit': limit,
        'calculateTotal': true,
      }, 'q'),
      Call('Email/get', {
        'accountId': _acc,
        '#ids': {'resultOf': 'q', 'name': 'Email/query', 'path': '/ids'},
        'properties': EmailSummary.properties,
      }, 'g'),
    ]);
    final emails = (r[1]['list'] as List).map((e) => EmailSummary.fromJson(e as Map<String, dynamic>)).toList();
    // O Email/get não garante a ordem: reordena pelos ids da busca.
    final order = {for (final (i, id) in (r[0]['ids'] as List).indexed) id as String: i};
    emails.sort((a, b) => (order[a.id] ?? 0).compareTo(order[b.id] ?? 0));
    return (emails: emails, total: (r[0]['total'] as num?)?.toInt() ?? emails.length);
  }

  /// Todas as mensagens de uma conversa, completas, da mais antiga à mais nova.
  Future<List<EmailFull>> thread(String threadId) async {
    await ensureSession();
    final r = await call([
      Call('Thread/get', {
        'accountId': _acc,
        'ids': [threadId]
      }, 't'),
      Call('Email/get', {
        'accountId': _acc,
        '#ids': {'resultOf': 't', 'name': 'Thread/get', 'path': '/list/*/emailIds'},
        'properties': EmailFull.properties,
        'fetchHTMLBodyValues': true,
        'fetchTextBodyValues': true,
        'maxBodyValueBytes': 2 * 1024 * 1024,
      }, 'g'),
    ]);
    final list = (r[1]['list'] as List).map((e) => EmailFull.fromJson(e as Map<String, dynamic>)).toList();
    list.sort((a, b) => a.summary.receivedAt.compareTo(b.summary.receivedAt));
    return list;
  }

  Future<EmailFull?> email(String id) async {
    await ensureSession();
    final r = await call([
      Call('Email/get', {
        'accountId': _acc,
        'ids': [id],
        'properties': EmailFull.properties,
        'fetchHTMLBodyValues': true,
        'fetchTextBodyValues': true,
      }, 'g'),
    ]);
    final list = r[0]['list'] as List;
    return list.isEmpty ? null : EmailFull.fromJson(list.first as Map<String, dynamic>);
  }

  Future<void> _update(Map<String, Map<String, dynamic>> patches) async {
    if (patches.isEmpty) return;
    await ensureSession();
    final r = await call([
      Call('Email/set', {'accountId': _acc, 'update': patches}, 'u')
    ]);
    final failed = (r[0]['notUpdated'] as Map?) ?? {};
    if (failed.isNotEmpty) {
      final e = failed.values.first as Map;
      throw JmapException((e['type'] as String?) ?? 'serverFail', e['description'] as String?);
    }
  }

  Future<void> setKeyword(Iterable<String> ids, String keyword, bool value) =>
      _update({for (final id in ids) id: {'keywords/$keyword': value ? true : null}});

  Future<void> markSeen(Iterable<String> ids, bool seen) => setKeyword(ids, r'$seen', seen);
  Future<void> setFlagged(Iterable<String> ids, bool flagged) => setKeyword(ids, r'$flagged', flagged);

  /// Move mensagens para [targetId], tirando de todas as outras pastas.
  Future<void> move(Iterable<String> ids, String targetId) =>
      _update({for (final id in ids) id: {'mailboxIds': {targetId: true}}});

  Future<void> destroy(Iterable<String> ids) async {
    await ensureSession();
    await call([
      Call('Email/set', {'accountId': _acc, 'destroy': ids.toList()}, 'd')
    ]);
  }

  /// Ids de todas as mensagens das conversas, para agir na conversa inteira.
  Future<List<String>> threadEmailIds(Iterable<String> threadIds) async {
    await ensureSession();
    final r = await call([
      Call('Thread/get', {'accountId': _acc, 'ids': threadIds.toList()}, 't')
    ]);
    return [
      for (final t in (r[0]['list'] as List)) ...((t as Map)['emailIds'] as List).cast<String>(),
    ];
  }

  // ----------------------------------------------------------------- envio
  Future<List<Identity>> identities() async {
    await ensureSession();
    final r = await call([Call('Identity/get', {'accountId': _acc, 'ids': null}, 'i')],
        using: const [_core, _mail, _submission]);
    return (r[0]['list'] as List).map((e) => Identity.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> updateSignature(String identityId, String signature) async {
    await ensureSession();
    await call([
      Call('Identity/set', {
        'accountId': _acc,
        'update': {
          identityId: {'textSignature': signature}
        }
      }, 'i')
    ], using: const [_core, _mail, _submission]);
  }

  /// Cria a mensagem em Rascunhos e a envia; ao ser aceita, ela vai para
  /// Enviados. [replaceDraftId] apaga o rascunho salvo antes.
  Future<void> send(OutgoingEmail email,
      {required String draftsId, required String sentId, String? replaceDraftId}) async {
    await ensureSession();
    final r = await call([
      Call('Email/set', {
        'accountId': _acc,
        'create': {'draft': email.toCreate(draftsId)},
        if (replaceDraftId != null) 'destroy': [replaceDraftId],
      }, 'e'),
      Call('EmailSubmission/set', {
        'accountId': _acc,
        'create': {
          'sub': {'identityId': email.from.id, 'emailId': '#draft'}
        },
        'onSuccessUpdateEmail': {
          '#sub': {
            'mailboxIds/$draftsId': null,
            'mailboxIds/$sentId': true,
            r'keywords/$draft': null,
          }
        },
      }, 's'),
    ], using: const [_core, _mail, _submission]);
    if ((r[0]['notCreated'] as Map?)?.isNotEmpty ?? false) throw _setError(r[0], 'draft');
    if ((r[1]['notCreated'] as Map?)?.isNotEmpty ?? false) throw _setError(r[1], 'sub');
  }

  /// Salva (ou substitui) um rascunho e devolve o id novo.
  Future<String> saveDraft(OutgoingEmail email, {required String draftsId, String? replaceDraftId}) async {
    await ensureSession();
    final r = await call([
      Call('Email/set', {
        'accountId': _acc,
        'create': {'draft': email.toCreate(draftsId)},
        if (replaceDraftId != null) 'destroy': [replaceDraftId],
      }, 'e'),
    ]);
    final created = (r[0]['created'] as Map?)?['draft'];
    if (created == null) throw _setError(r[0], 'draft');
    return created['id'] as String;
  }

  Future<Attachment> upload(Uint8List bytes, String name, String type) async {
    final s = await ensureSession();
    final url = s.uploadUrl.replaceAll('{accountId}', Uri.encodeComponent(s.accountId));
    final r = await _send<Map<String, dynamic>>(
      (o) => _dio.post(url, data: Stream.fromIterable([bytes]), options: o.copyWith(headers: {
            ...?o.headers,
            Headers.contentLengthHeader: bytes.length,
          })),
      contentType: type,
    );
    return Attachment(
      blobId: r.data!['blobId'] as String,
      name: name,
      type: (r.data!['type'] as String?) ?? type,
      size: (r.data!['size'] as num?)?.toInt() ?? bytes.length,
    );
  }

  String downloadUrl(Attachment a) {
    final s = _session!;
    return s.downloadUrl
        .replaceAll('{accountId}', Uri.encodeComponent(s.accountId))
        .replaceAll('{blobId}', Uri.encodeComponent(a.blobId))
        .replaceAll('{name}', Uri.encodeComponent(a.name))
        .replaceAll('{type}', Uri.encodeComponent(a.type));
  }

  Future<Uint8List> download(Attachment a) async {
    await ensureSession();
    final r = await _send<List<int>>((o) => _dio.get(downloadUrl(a), options: o),
        responseType: ResponseType.bytes);
    return Uint8List.fromList(r.data!);
  }

  // ------------------------------------------------------- conta e ajustes
  Future<Quota?> quota() async {
    final s = await ensureSession();
    if (!s.capabilities.contains(_quota)) return null;
    final r = await call([Call('Quota/get', {'accountId': _acc, 'ids': null}, 'q')],
        using: const [_core, _quota]);
    final list = (r[0]['list'] as List).cast<Map>();
    final mail = list.where((q) => q['resourceType'] == 'octets').toList();
    if (mail.isEmpty) return null;
    final q = mail.first;
    return Quota((q['used'] as num?)?.toInt() ?? 0, (q['hardLimit'] as num?)?.toInt());
  }

  Future<VacationResponse> vacation() async {
    await ensureSession();
    final r = await call([
      Call('VacationResponse/get', {
        'accountId': _acc,
        'ids': ['singleton']
      }, 'v')
    ], using: const [_core, _vacation]);
    final list = r[0]['list'] as List;
    if (list.isEmpty) return const VacationResponse(false, '', '');
    final v = list.first as Map;
    return VacationResponse(
        (v['isEnabled'] as bool?) ?? false, (v['subject'] as String?) ?? '', (v['textBody'] as String?) ?? '');
  }

  Future<void> setVacation(VacationResponse v) async {
    await ensureSession();
    await call([
      Call('VacationResponse/set', {
        'accountId': _acc,
        'update': {
          'singleton': {
            'isEnabled': v.enabled,
            'subject': v.subject.isEmpty ? null : v.subject,
            'textBody': v.text,
          }
        }
      }, 'v')
    ], using: const [_core, _vacation]);
  }
}
