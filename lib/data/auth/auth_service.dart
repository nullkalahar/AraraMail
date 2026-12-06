import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/config.dart';

/// Tokens OAuth guardados no armazenamento seguro (Keystore do Android).
class AuthTokens {
  final String accessToken;
  final String? refreshToken;
  final DateTime expiresAt;

  const AuthTokens(this.accessToken, this.refreshToken, this.expiresAt);

  bool get expired => DateTime.now().isAfter(expiresAt.subtract(const Duration(seconds: 60)));

  Map<String, dynamic> toJson() => {
        'access': accessToken,
        'refresh': refreshToken,
        'exp': expiresAt.toIso8601String(),
      };

  static AuthTokens fromJson(Map<String, dynamic> j) =>
      AuthTokens(j['access'] as String, j['refresh'] as String?, DateTime.parse(j['exp'] as String));

  static AuthTokens fromTokenResponse(Map<String, dynamic> j, {String? previousRefresh}) {
    final expiresIn = (j['expires_in'] as num?)?.toInt() ?? 3600;
    return AuthTokens(
      j['access_token'] as String,
      (j['refresh_token'] as String?) ?? previousRefresh,
      DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }
}

class AuthException implements Exception {
  final String message;
  AuthException(this.message);
  @override
  String toString() => message;
}

/// O servidor pediu o código de dois fatores; repita [AuthService.login] com `otp`.
class MfaRequired implements Exception {}

/// Login OAuth 2.0 com o Stalwart, feito dentro do app: a tela de login
/// nativa manda usuário e senha uma única vez à API de login do próprio
/// servidor (a mesma que a página /login usa), recebe um código de
/// autorização e troca por tokens com PKCE. A senha nunca é guardada; só os
/// tokens, no armazenamento seguro. Funciona também no isolate de segundo
/// plano (WorkManager), que só usa [validTokens].
class AuthService {
  static const _key = 'araramail.tokens';
  final FlutterSecureStorage _storage;
  final Dio _dio;
  AuthTokens? _cached;
  Future<AuthTokens?>? _refreshing;

  AuthService({FlutterSecureStorage? storage, Dio? dio})
      : _storage = storage ?? const FlutterSecureStorage(),
        _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 20)));

  Future<bool> get isLoggedIn async => (await _load()) != null;

  Future<AuthTokens?> _load() async {
    if (_cached != null) return _cached;
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    try {
      _cached = AuthTokens.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      await _storage.delete(key: _key);
    }
    return _cached;
  }

  Future<void> _save(AuthTokens t) async {
    _cached = t;
    await _storage.write(key: _key, value: jsonEncode(t.toJson()));
  }

  /// Login com usuário e senha na tela do app. Lança [MfaRequired] se a
  /// conta tem dois fatores e [otp] não veio, e [AuthException] se recusado.
  Future<void> login(String account, String password, {String? otp}) async {
    final verifier = _randomUrlSafe(48);
    final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final Map<String, dynamic> r;
    try {
      r = (await _dio.post<Map<String, dynamic>>(
        AppConfig.loginApi,
        data: {
          'type': 'authCode',
          'accountName': account,
          'accountSecret': password,
          'clientId': AppConfig.clientId,
          'redirectUri': AppConfig.redirectUrl,
          'scope': AppConfig.scopes.join(' '),
          'state': _randomUrlSafe(16),
          'nonce': _randomUrlSafe(16),
          'codeChallenge': challenge,
          'codeChallengeMethod': 'S256',
          if (otp != null && otp.isNotEmpty) 'mfaToken': otp,
        },
        options: Options(contentType: Headers.jsonContentType, responseType: ResponseType.json),
      ))
          .data!;
    } on DioException catch (e) {
      if (e.response == null) rethrow; // sem rede: a tela mostra a mensagem de conexão
      throw AuthException('O servidor recusou o login (HTTP ${e.response!.statusCode}). Tente de novo.');
    }
    switch (r['type']) {
      case 'authenticated':
        final code = r['client_code'];
        if (code is! String) throw AuthException('Resposta inesperada do servidor.');
        await _exchangeCode(code, verifier);
      case 'mfaRequired':
        if (otp != null && otp.isNotEmpty) throw AuthException('Código de verificação incorreto.');
        throw MfaRequired();
      case 'failure':
        throw AuthException(
            otp != null && otp.isNotEmpty ? 'Código de verificação incorreto.' : 'Usuário ou senha incorretos.');
      default:
        throw AuthException('Resposta inesperada do servidor.');
    }
  }

  Future<void> _exchangeCode(String code, String verifier) async {
    try {
      final r = await _dio.post<Map<String, dynamic>>(
        AppConfig.tokenEndpoint,
        data: {
          'grant_type': 'authorization_code',
          'code': code,
          'client_id': AppConfig.clientId,
          'redirect_uri': AppConfig.redirectUrl,
          'code_verifier': verifier,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      await _save(AuthTokens.fromTokenResponse(r.data!));
    } on DioException catch (e) {
      if (e.response == null) rethrow;
      throw AuthException('O servidor não emitiu o acesso. Tente de novo.');
    }
  }

  static String _randomUrlSafe(int bytes) {
    final rnd = Random.secure();
    return base64Url.encode(List<int>.generate(bytes, (_) => rnd.nextInt(256))).replaceAll('=', '');
  }

  /// Token válido, renovado pelo refresh_token se preciso. `null` = sem login.
  Future<AuthTokens?> validTokens({bool forceRefresh = false}) async {
    final t = await _load();
    if (t == null) return null;
    if (!forceRefresh && !t.expired) return t;
    return _refreshing ??= _refresh(t).whenComplete(() => _refreshing = null);
  }

  Future<AuthTokens?> _refresh(AuthTokens t) async {
    final refresh = t.refreshToken;
    if (refresh == null) {
      await logout();
      return null;
    }
    try {
      final r = await _dio.post<Map<String, dynamic>>(
        AppConfig.tokenEndpoint,
        data: {'grant_type': 'refresh_token', 'refresh_token': refresh, 'client_id': AppConfig.clientId},
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final n = AuthTokens.fromTokenResponse(r.data!, previousRefresh: refresh);
      await _save(n);
      return n;
    } on DioException catch (e) {
      // Sem rede: mantém o token antigo e tenta depois. Recusado: sai.
      final code = e.response?.statusCode;
      if (code == 400 || code == 401) {
        await logout();
        return null;
      }
      return t;
    }
  }

  Future<void> logout() async {
    _cached = null;
    await _storage.delete(key: _key);
  }
}
