import 'dart:convert';

import 'package:araramail/core/config.dart';
import 'package:araramail/data/auth/auth_service.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Servidor falso: a API de login (/api/auth) e o endpoint de token.
class FakeStalwart implements HttpClientAdapter {
  final String Function(Map<String, dynamic> body) loginReply;
  Map<String, dynamic>? loginBody;
  Map<String, String>? tokenBody;

  FakeStalwart(this.loginReply);

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? body, Future<void>? cancel) async {
    const json = {
      Headers.contentTypeHeader: ['application/json']
    };
    if (o.uri.toString() == AppConfig.loginApi) {
      loginBody = (o.data is String ? jsonDecode(o.data as String) : o.data) as Map<String, dynamic>;
      return ResponseBody.fromString(loginReply(loginBody!), 200, headers: json);
    }
    if (o.uri.toString() == AppConfig.tokenEndpoint) {
      tokenBody = o.data is String
          ? Uri.splitQueryString(o.data as String)
          : (o.data as Map).map((k, v) => MapEntry('$k', '$v'));
      return ResponseBody.fromString(
          jsonEncode({'access_token': 'A', 'refresh_token': 'R', 'expires_in': 3600}), 200,
          headers: json);
    }
    return ResponseBody.fromString('{}', 404, headers: json);
  }

  @override
  void close({bool force = false}) {}
}

AuthService _auth(FakeStalwart s) => AuthService(dio: Dio()..httpClientAdapter = s);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('endereço: só o nome usa @araramail.com.br; outros domínios por inteiro', () {
    expect(AppConfig.loginAddress(' Lucas '), 'lucas@araramail.com.br');
    expect(AppConfig.loginAddress('lucas@araramail.com.br'), 'lucas@araramail.com.br');
    expect(AppConfig.loginAddress('Lucas@AraraVPN.com.br'), 'lucas@araravpn.com.br');
  });

  test('senha certa: código de autorização trocado por tokens com PKCE', () async {
    final s = FakeStalwart((_) => jsonEncode({'type': 'authenticated', 'client_code': 'C1'}));
    final auth = _auth(s);
    await auth.login('eu@araravpn.com.br', 'segredo');

    final b = s.loginBody!;
    expect(b['type'], 'authCode');
    expect(b['accountName'], 'eu@araravpn.com.br');
    expect(b['accountSecret'], 'segredo');
    expect(b['clientId'], AppConfig.clientId);
    expect(b['redirectUri'], AppConfig.redirectUrl);
    expect(b['codeChallengeMethod'], 'S256');
    expect(b.containsKey('mfaToken'), isFalse);

    final t = s.tokenBody!;
    expect(t['grant_type'], 'authorization_code');
    expect(t['code'], 'C1');
    expect(t['redirect_uri'], AppConfig.redirectUrl);
    final challenge = base64Url.encode(sha256.convert(ascii.encode(t['code_verifier']!)).bytes).replaceAll('=', '');
    expect(challenge, b['codeChallenge']);

    final tokens = await auth.validTokens();
    expect(tokens!.accessToken, 'A');
    expect(tokens.refreshToken, 'R');
    // A senha não vai para o armazenamento.
    expect(jsonEncode(tokens.toJson()), isNot(contains('segredo')));
  });

  test('senha errada vira mensagem clara e não guarda nada', () async {
    final auth = _auth(FakeStalwart((_) => jsonEncode({'type': 'failure'})));
    await expectLater(auth.login('eu@araravpn.com.br', 'x'),
        throwsA(isA<AuthException>().having((e) => e.message, 'm', 'Usuário ou senha incorretos.')));
    expect(await auth.isLoggedIn, isFalse);
  });

  test('dois fatores: pede o código e repete com mfaToken', () async {
    final s = FakeStalwart((b) => jsonEncode(b['mfaToken'] == '123456'
        ? {'type': 'authenticated', 'client_code': 'C2'}
        : {'type': 'mfaRequired'}));
    final auth = _auth(s);
    await expectLater(auth.login('eu@araravpn.com.br', 'segredo'), throwsA(isA<MfaRequired>()));
    await auth.login('eu@araravpn.com.br', 'segredo', otp: '123456');
    expect(s.loginBody!['mfaToken'], '123456');
    expect(s.tokenBody!['code'], 'C2');
    expect(await auth.isLoggedIn, isTrue);
  });
}
