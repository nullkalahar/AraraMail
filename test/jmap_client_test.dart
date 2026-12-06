import 'dart:convert';

import 'package:araramail/data/auth/auth_service.dart';
import 'package:araramail/data/jmap/jmap_client.dart';
import 'package:araramail/data/jmap/models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Autenticação falsa: token fixo, sem armazenamento seguro.
class FakeAuth extends AuthService {
  int refreshes = 0;
  @override
  Future<AuthTokens?> validTokens({bool forceRefresh = false}) async {
    if (forceRefresh) refreshes++;
    return AuthTokens('tok$refreshes', 'r', DateTime.now().add(const Duration(hours: 1)));
  }
}

/// Servidor JMAP falso: grava os pedidos e responde pelo nome do método.
class FakeServer implements HttpClientAdapter {
  final requests = <Map<String, dynamic>>[];
  final auths = <String>[];
  int unauthorizedOnce = 0;
  final Map<String, Map<String, dynamic> Function(Map<String, dynamic> args)> handlers;

  FakeServer(this.handlers);

  static const session = {
    'capabilities': {
      'urn:ietf:params:jmap:core': {},
      'urn:ietf:params:jmap:mail': {},
      'urn:ietf:params:jmap:submission': {},
      'urn:ietf:params:jmap:websocket': {'url': 'wss://mail.example/jmap/ws', 'supportsPush': true},
    },
    'accounts': {'a1': {}},
    'primaryAccounts': {'urn:ietf:params:jmap:mail': 'a1'},
    'username': 'eu@araravpn.com.br',
    'apiUrl': 'https://mail.example/jmap/',
    'downloadUrl': 'https://mail.example/jmap/download/{accountId}/{blobId}/{name}?accept={type}',
    'uploadUrl': 'https://mail.example/jmap/upload/{accountId}/',
    'eventSourceUrl': 'https://mail.example/jmap/eventsource/',
    'state': '1',
  };

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    auths.add(o.headers['Authorization'] as String);
    if (unauthorizedOnce > 0) {
      unauthorizedOnce--;
      return ResponseBody.fromString('{}', 401, headers: _json);
    }
    if (o.method == 'GET') return ResponseBody.fromString(jsonEncode(session), 200, headers: _json);
    final req = jsonDecode(o.data as String) as Map<String, dynamic>;
    requests.add(req);
    final responses = [
      for (final c in req['methodCalls'] as List)
        [c[0], handlers[c[0]]!((c[1] as Map).cast<String, dynamic>()), c[2]]
    ];
    return ResponseBody.fromString(jsonEncode({'methodResponses': responses, 'sessionState': '1'}), 200,
        headers: _json);
  }

  static const _json = {
    Headers.contentTypeHeader: ['application/json']
  };

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _email(String id, String date, {bool seen = false}) => {
      'id': id,
      'threadId': 't$id',
      'mailboxIds': {'inbox': true},
      'keywords': {if (seen) r'$seen': true},
      'from': [
        {'name': 'Ana', 'email': 'ana@exemplo.com'}
      ],
      'to': [
        {'email': 'eu@araravpn.com.br'}
      ],
      'subject': 'Assunto $id',
      'receivedAt': date,
      'preview': 'prévia',
      'hasAttachment': false,
    };

JmapClient _client(FakeServer s, [FakeAuth? auth]) =>
    JmapClient(auth ?? FakeAuth(), dio: Dio()..httpClientAdapter = s);

void main() {
  test('sessão: conta de e-mail, URLs e WebSocket', () async {
    final s = FakeServer({});
    final c = _client(s);
    final session = await c.ensureSession();
    expect(session.accountId, 'a1');
    expect(session.username, 'eu@araravpn.com.br');
    expect(session.webSocketUrl, 'wss://mail.example/jmap/ws');
    expect(s.auths.single, 'Bearer tok0');
  });

  test('query: uma requisição com referência #ids e ordem da busca preservada', () async {
    final s = FakeServer({
      'Email/query': (a) => {
            'ids': ['2', '1'],
            'total': 7,
            'position': 0,
          },
      // O servidor pode devolver fora de ordem.
      'Email/get': (a) => {
            'list': [_email('1', '2026-12-01T10:00:00Z'), _email('2', '2026-12-02T10:00:00Z', seen: true)],
          },
    });
    final r = await _client(s).query(mailboxId: 'inbox');
    expect(r.emails.map((e) => e.id), ['2', '1']);
    expect(r.total, 7);
    expect(r.emails.first.seen, isTrue);
    expect(r.emails.last.from.first.display, 'Ana');
    final calls = s.requests.single['methodCalls'] as List;
    expect(calls.length, 2);
    expect(calls[0][1]['filter'], {'inMailbox': 'inbox'});
    expect(calls[0][1]['collapseThreads'], isTrue);
    expect(calls[1][1]['#ids'], {'resultOf': 'q', 'name': 'Email/query', 'path': '/ids'});
  });

  test('401 renova o token uma vez e repete', () async {
    final auth = FakeAuth();
    final s = FakeServer({})..unauthorizedOnce = 1;
    await _client(s, auth).ensureSession();
    expect(auth.refreshes, 1);
    expect(s.auths, ['Bearer tok0', 'Bearer tok1']);
  });

  test('erro de método vira JmapException', () async {
    final c = JmapClient(FakeAuth(), dio: Dio()..httpClientAdapter = _ErrorServer());
    await expectLater(
        c.mailboxes(), throwsA(isA<JmapException>().having((e) => e.toString(), 'mensagem', 'Sem permissão')));
  });

  test('envio: cria em Rascunhos e move para Enviados ao ser aceito', () async {
    final s = FakeServer({
      'Email/set': (a) => {
            'created': {
              'draft': {'id': 'e9'}
            }
          },
      'EmailSubmission/set': (a) => {
            'created': {
              'sub': {'id': 's1'}
            }
          },
    });
    const me = Identity('i1', 'Eu', 'eu@araravpn.com.br', '');
    await _client(s).send(
      OutgoingEmail(
        from: me,
        to: EmailAddress.parseList('Ana <ana@exemplo.com>, bia@exemplo.com'),
        subject: 'Oi',
        text: 'Olá',
        inReplyTo: '<m1@x>',
        references: const ['<m0@x>', '<m1@x>'],
      ),
      draftsId: 'drafts',
      sentId: 'sent',
      replaceDraftId: 'old',
    );
    final req = s.requests.single;
    expect(req['using'], contains('urn:ietf:params:jmap:submission'));
    final calls = req['methodCalls'] as List;
    final create = calls[0][1]['create']['draft'] as Map;
    expect(create['mailboxIds'], {'drafts': true});
    expect(create['to'], [
      {'name': 'Ana', 'email': 'ana@exemplo.com'},
      {'email': 'bia@exemplo.com'}
    ]);
    expect(create['inReplyTo'], ['<m1@x>']);
    expect(create['bodyValues']['body']['value'], 'Olá');
    expect(calls[0][1]['destroy'], ['old']);
    final sub = calls[1][1];
    expect(sub['create']['sub'], {'identityId': 'i1', 'emailId': '#draft'});
    expect(sub['onSuccessUpdateEmail']['#sub'], {
      'mailboxIds/drafts': null,
      'mailboxIds/sent': true,
      r'keywords/$draft': null,
    });
  });

  test('marcar como lida e mover usam patches do Email/set', () async {
    final s = FakeServer({'Email/set': (a) => {'updated': {}}});
    final c = _client(s);
    await c.markSeen(['a', 'b'], true);
    await c.move(['a'], 'archive');
    final seen = (s.requests[0]['methodCalls'] as List)[0][1]['update'];
    expect(seen, {
      'a': {r'keywords/$seen': true},
      'b': {r'keywords/$seen': true},
    });
    final move = (s.requests[1]['methodCalls'] as List)[0][1]['update'];
    expect(move, {
      'a': {
        'mailboxIds': {'archive': true}
      }
    });
  });

  test('downloadUrl preenche o modelo da sessão', () async {
    final c = _client(FakeServer({}));
    await c.ensureSession();
    final url = c.downloadUrl(const Attachment(blobId: 'B 1', name: 'nota fiscal.pdf', type: 'application/pdf', size: 1));
    expect(url, 'https://mail.example/jmap/download/a1/B%201/nota%20fiscal.pdf?accept=application%2Fpdf');
  });
}

class _ErrorServer implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    if (o.method == 'GET') {
      return ResponseBody.fromString(jsonEncode(FakeServer.session), 200, headers: FakeServer._json);
    }
    return ResponseBody.fromString(
        jsonEncode({
          'methodResponses': [
            ['error', {'type': 'forbidden', 'description': 'Sem permissão'}, 'm']
          ]
        }),
        200,
        headers: FakeServer._json);
  }

  @override
  void close({bool force = false}) {}
}
