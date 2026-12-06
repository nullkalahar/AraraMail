import 'package:araramail/data/jmap/models.dart';
import 'package:araramail/presentation/widgets/html_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EmailAddress.parseList', () {
    test('nomes, aspas e separadores', () {
      final l = EmailAddress.parseList('"Ana Lima" <ana@x.com>; bia@y.com , ,Carlos <c@z.com>');
      expect(l.map((a) => a.email), ['ana@x.com', 'bia@y.com', 'c@z.com']);
      expect(l.map((a) => a.name), ['Ana Lima', null, 'Carlos']);
    });

    test('validação simples', () {
      expect(EmailAddress.isValid('a@b.com'), isTrue);
      expect(EmailAddress.isValid('a@b'), isFalse);
      expect(EmailAddress.isValid('sem arroba'), isFalse);
    });
  });

  test('EmailFull junta as partes de texto e HTML', () {
    final e = EmailFull.fromJson({
      'id': '1',
      'threadId': 't',
      'subject': 's',
      'receivedAt': '2026-12-06T12:00:00Z',
      'htmlBody': [
        {'partId': '2', 'type': 'text/html'}
      ],
      'textBody': [
        {'partId': '1', 'type': 'text/plain'}
      ],
      'bodyValues': {
        '1': {'value': 'texto'},
        '2': {'value': '<p>html</p>'},
      },
      'attachments': [
        {'blobId': 'b', 'name': 'logo.png', 'type': 'image/png', 'size': 10, 'cid': '<logo@x>', 'disposition': 'inline'},
        {'blobId': 'c', 'name': 'a.pdf', 'type': 'application/pdf', 'size': 99},
      ],
      'messageId': ['<m@x>'],
    });
    expect(e.html, '<p>html</p>');
    expect(e.text, 'texto');
    expect(e.messageId, '<m@x>');
    expect(e.attachments.first.cid, 'logo@x');
    expect(e.attachments.first.isInline, isTrue);
    expect(e.attachments.last.isInline, isFalse);
  });

  test('Mailbox: nomes das pastas do sistema em português', () {
    expect(const Mailbox(id: '1', name: 'Junk Mail', role: 'junk').displayName, 'Spam');
    expect(const Mailbox(id: '2', name: 'Projetos').displayName, 'Projetos');
  });

  group('MessageHtml', () {
    const html = '<p>Oi</p><img src="https://track.example/p.gif" width="1" height="1">'
        '<img src="https://cdn.example/foto.jpg"><img src="cid:logo@x"><script>alert(1)</script>';

    test('bloqueia tudo da rede por padrão', () {
      final doc = MessageHtml.build(html: html, text: null, loadRemote: false, inlineImages: {});
      expect(doc, contains("default-src 'none'"));
      expect(doc, contains("img-src data:;"));
      expect(doc, isNot(contains('img-src data: https:')));
      expect(doc, contains("script-src 'none'"));
      expect(MessageHtml.hasRemoteContent(html), isTrue);
    });

    test('ao carregar imagens, libera https e remove pixels 1x1', () {
      final doc = MessageHtml.build(html: html, text: null, loadRemote: true, inlineImages: {});
      expect(doc, contains('img-src data: https:'));
      expect(doc, isNot(contains('track.example')));
      expect(doc, contains('cdn.example/foto.jpg'));
    });

    test('troca cid: pela imagem embutida', () {
      final doc =
          MessageHtml.build(html: html, text: null, loadRemote: false, inlineImages: {'logo@x': 'data:image/png;base64,AA'});
      expect(doc, contains('src="data:image/png;base64,AA"'));
      expect(doc, isNot(contains('cid:logo@x')));
    });

    test('texto puro é escapado e os links viram âncoras', () {
      final doc = MessageHtml.build(
          html: null, text: '<b>não</b> veja https://arara.com.br', loadRemote: false, inlineImages: {});
      expect(doc, contains('&lt;b&gt;não&lt;/b&gt;'));
      expect(doc, contains('<a href="https://arara.com.br">'));
    });

    test('remoto detectado também em CSS', () {
      expect(MessageHtml.hasRemoteContent('<div style="background:url(https://x/y.png)">'), isTrue);
      expect(MessageHtml.hasRemoteContent('<p>sem nada</p>'), isFalse);
    });
  });
}
