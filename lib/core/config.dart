/// Endereços do servidor Arara Mail (Stalwart).
///
/// Tudo aqui é público: o mesmo que o DNS e o `/.well-known` do servidor já
/// informam. O login é feito na tela do app, pela API de login do servidor,
/// com OAuth 2.0 + PKCE; o app não guarda senhas, só os tokens.
class AppConfig {
  static const String serverBase = 'https://mail.araravpn.com.br';
  static const String sessionUrl = '$serverBase/jmap/session';
  static const String issuer = serverBase;
  static const String loginApi = '$serverBase/api/auth';
  static const String tokenEndpoint = '$serverBase/auth/token';

  /// Cliente público (sem segredo), como o Stalwart aceita para apps.
  static const String clientId = 'araramail-android';
  static const String redirectUrl = 'br.com.araramail:/oauth';
  static const List<String> scopes = [
    'openid',
    'offline_access',
    'urn:ietf:params:oauth:scope:mail',
  ];

  static const String mailDomain = 'araravpn.com.br';
  static const String shieldUrl = 'https://araravpn.com.br/shield';
}
