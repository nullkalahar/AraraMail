// Gera capturas das telas sem aparelho nem emulador, com dados de exemplo.
// Uso: flutter test tool/screenshots_test.dart  (saída em build/screenshots/)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:araramail/core/theme.dart';
import 'package:araramail/data/auth/auth_service.dart';
import 'package:araramail/data/cache/cache_store.dart';
import 'package:araramail/data/jmap/jmap_client.dart';
import 'package:araramail/data/jmap/models.dart';
import 'package:araramail/presentation/mail_controller.dart';
import 'package:araramail/presentation/screens/compose_screen.dart';
import 'package:araramail/presentation/screens/inbox_screen.dart';
import 'package:araramail/presentation/screens/login_screen.dart';
import 'package:araramail/presentation/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

// Fontes reais: IBM Plex do app e ícones do próprio SDK; o `flutter test` define FLUTTER_ROOT.
final _fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';

class _NoAuth extends AuthService {
  @override
  Future<AuthTokens?> validTokens({bool forceRefresh = false}) async => null;
}

class _DemoMail extends MailController {
  _DemoMail() : super(_NoAuth(), JmapClient(_NoAuth()), CacheStore()) {
    final now = DateTime.now();
    loggedIn = true;
    username = 'equipe@araravpn.com.br';
    identities = const [Identity('i1', 'Equipe Arara', 'equipe@araravpn.com.br', 'Equipe Arara')];
    mailboxes = const [
      Mailbox(id: 'in', name: 'Inbox', role: 'inbox', unreadThreads: 3),
      Mailbox(id: 'dr', name: 'Drafts', role: 'drafts'),
      Mailbox(id: 'se', name: 'Sent', role: 'sent'),
      Mailbox(id: 'ar', name: 'Archive', role: 'archive'),
      Mailbox(id: 'ju', name: 'Junk', role: 'junk'),
      Mailbox(id: 'tr', name: 'Trash', role: 'trash'),
      Mailbox(id: 'f1', name: 'Infraestrutura', unreadThreads: 1),
      Mailbox(id: 'f2', name: 'Parceiros'),
    ];
    mailboxId = 'in';
    EmailSummary e(String id, String name, String email, String subject, String preview, Duration ago,
            {bool seen = false, bool flagged = false, bool attach = false}) =>
        EmailSummary(
          id: id,
          threadId: 't$id',
          mailboxIds: const {'in'},
          keywords: {if (seen) r'$seen', if (flagged) r'$flagged'},
          from: [EmailAddress(email, name: name)],
          to: const [EmailAddress('equipe@araravpn.com.br')],
          subject: subject,
          receivedAt: now.subtract(ago),
          preview: preview,
          hasAttachment: attach,
        );
    emails = [
      e('1', 'GitHub', 'notifications@github.com', '[AraraBrowser] CI: todos os jobs passaram',
          'Núcleo, Navegador e Cadeia de suprimentos concluídos com sucesso em main.', const Duration(minutes: 4)),
      e('2', 'Marina Costa', 'marina@araravpn.com.br', 'Novo nó de saída em São Paulo',
          'O servidor chegou hoje. Proponho a instalação na quinta, depois do backup.', const Duration(minutes: 38),
          flagged: true),
      e('3', 'Google Play Console', 'no-reply@google.com', 'AraraShield: nova versão aprovada',
          'A versão 1.0.1 (3) do AraraShield foi publicada na produção.', const Duration(hours: 2)),
      e('4', 'Rafael Lima', 'rafael@exemplo.com.br', 'Proposta de parceria',
          'Segue em anexo a proposta para a integração com o nosso provedor.', const Duration(hours: 5),
          seen: true, attach: true),
      e('5', 'Let\'s Encrypt', 'expiry@letsencrypt.org', 'Renovação de certificado',
          'O certificado de mail.araravpn.com.br foi renovado automaticamente.', const Duration(days: 1),
          seen: true),
      e('6', 'Ana Souza', 'ana@araravpn.com.br', 'Re: Textos da página do Shield',
          'Ficou ótimo! Só ajustaria a frase do topo para deixar claro que é grátis.', const Duration(days: 2),
          seen: true),
      e('7', 'Stalwart', 'postmaster@araravpn.com.br', 'Relatório DMARC semanal',
          '100% das mensagens alinhadas com SPF e DKIM nesta semana.', const Duration(days: 4), seen: true),
    ];
    total = emails.length;
  }

  @override
  Future<void> start() async {}
  @override
  Future<void> refresh({bool full = false, bool quiet = false}) async {}
  @override
  Future<void> loadMore() async {}
}

Future<void> _loadFonts() async {
  Future<void> family(String name, List<String> files, {String dir = ''}) async {
    final l = FontLoader(name);
    for (final f in files) {
      final bytes = File(dir.isEmpty ? '$_fonts/$f' : '$dir/$f').readAsBytesSync();
      l.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await l.load();
  }

  await family(
    'IBMPlexSans',
    ['IBMPlexSans-Regular.ttf', 'IBMPlexSans-Medium.ttf', 'IBMPlexSans-SemiBold.ttf', 'IBMPlexSans-Bold.ttf'],
    dir: 'assets/fonts',
  );
  await family('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

final _key = GlobalKey();

Widget _app(Widget home, MailController mail, {Brightness b = Brightness.dark}) => ProviderScope(
      overrides: [mailProvider.overrideWith((ref) => mail)],
      child: RepaintBoundary(
        key: _key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: araraTheme(b),
          locale: const Locale('pt', 'BR'),
          supportedLocales: const [Locale('pt', 'BR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: home,
        ),
      ),
    );

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.runAsync(() async {
    final boundary = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.5);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final f = File('build/screenshots/$name.png')..createSync(recursive: true);
    f.writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    await _loadFonts();
  });

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412 * 2.5, 892 * 2.5);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
  }

  testWidgets('login', (tester) async {
    await phone(tester);
    await tester.pumpWidget(_app(const LoginScreen(), _DemoMail()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await _shot(tester, '1-login');
  });

  testWidgets('caixa de entrada', (tester) async {
    await phone(tester);
    await tester.pumpWidget(_app(const InboxScreen(), _DemoMail()));
    await _shot(tester, '2-caixa-de-entrada');
  });

  testWidgets('gaveta', (tester) async {
    await phone(tester);
    await tester.pumpWidget(_app(const InboxScreen(), _DemoMail()));
    await tester.tap(find.byTooltip('Abrir menu de navegação'));
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await _shot(tester, '3-pastas');
  });

  testWidgets('escrever', (tester) async {
    await phone(tester);
    await tester.pumpWidget(_app(const ComposeScreen(), _DemoMail()));
    await tester.pump();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Marina Costa <marina@araravpn.com.br>');
    await tester.enterText(fields.at(1), 'Instalação do nó de São Paulo');
    await tester.enterText(fields.at(2),
        'Oi, Marina!\n\nQuinta funciona. Faço o backup na quarta à noite e te aviso.\n\n-- \nEquipe Arara');
    await tester.tap(find.byIcon(Icons.expand_more));
    await _shot(tester, '4-escrever');
  });

  testWidgets('configurações', (tester) async {
    await phone(tester);
    await tester.pumpWidget(_app(const SettingsScreen(), _DemoMail()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await _shot(tester, '5-configuracoes');
  });

  testWidgets('caixa de entrada (tema claro)', (tester) async {
    await phone(tester);
    await tester.pumpWidget(_app(const InboxScreen(), _DemoMail(), b: Brightness.light));
    await _shot(tester, '6-caixa-de-entrada-claro');
  });
}
