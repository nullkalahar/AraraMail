import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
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

/// Código exibido no login por dispositivo (RFC 8628).
class DeviceCode {
  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final String? verificationUriComplete;
  final int interval;
  final DateTime expiresAt;

  DeviceCode(this.deviceCode, this.userCode, this.verificationUri, this.verificationUriComplete,
      this.interval, this.expiresAt);
}

class AuthException implements Exception {
  final String message;
  AuthException(this.message);
  @override
  String toString() => message;
}

/// Login OAuth 2.0 com o Stalwart: PKCE pelo navegador do sistema ou, como
/// alternativa, código de dispositivo. Funciona também no isolate de segundo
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

  static const _serviceConfig = AuthorizationServiceConfiguration(
    authorizationEndpoint: AppConfig.authorizationEndpoint,
    tokenEndpoint: AppConfig.tokenEndpoint,
  );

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

  /// Login pelo navegador do sistema (Custom Tab), com PKCE.
  Future<void> loginWithBrowser() async {
    final AuthorizationTokenResponse r;
    try {
      r = await const FlutterAppAuth().authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          AppConfig.clientId,
          AppConfig.redirectUrl,
          serviceConfiguration: _serviceConfig,
          scopes: AppConfig.scopes,
        ),
      );
    } on FlutterAppAuthUserCancelledException {
      throw AuthException('Login cancelado.');
    } catch (e) {
      throw AuthException('Não foi possível entrar pelo navegador. Tente o login por código.');
    }
    final access = r.accessToken;
    if (access == null) throw AuthException('O servidor não devolveu um token.');
    await _save(AuthTokens(
      access,
      r.refreshToken,
      r.accessTokenExpirationDateTime ?? DateTime.now().add(const Duration(hours: 1)),
    ));
  }

  /// Primeira etapa do login por código: o usuário confirma em outro
  /// navegador (ou neste aparelho) e o app espera em [pollDeviceCode].
  Future<DeviceCode> startDeviceLogin() async {
    final r = await _dio.post<Map<String, dynamic>>(
      AppConfig.deviceEndpoint,
      data: {'client_id': AppConfig.clientId, 'scope': AppConfig.scopes.join(' ')},
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final j = r.data!;
    return DeviceCode(
      j['device_code'] as String,
      j['user_code'] as String,
      j['verification_uri'] as String,
      j['verification_uri_complete'] as String?,
      (j['interval'] as num?)?.toInt() ?? 5,
      DateTime.now().add(Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 600)),
    );
  }

  Future<void> pollDeviceCode(DeviceCode code, {bool Function()? cancelled}) async {
    var interval = code.interval;
    while (DateTime.now().isBefore(code.expiresAt)) {
      await Future<void>.delayed(Duration(seconds: interval));
      if (cancelled?.call() ?? false) throw AuthException('Login cancelado.');
      try {
        final r = await _dio.post<Map<String, dynamic>>(
          AppConfig.tokenEndpoint,
          data: {
            'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
            'device_code': code.deviceCode,
            'client_id': AppConfig.clientId,
          },
          options: Options(contentType: Headers.formUrlEncodedContentType),
        );
        await _save(AuthTokens.fromTokenResponse(r.data!));
        return;
      } on DioException catch (e) {
        final err = (e.response?.data is Map) ? (e.response!.data as Map)['error'] : null;
        if (err == 'authorization_pending') continue;
        if (err == 'slow_down') {
          interval += 5;
          continue;
        }
        throw AuthException(err == 'access_denied' ? 'Acesso negado.' : 'O código expirou ou foi recusado.');
      }
    }
    throw AuthException('O código expirou. Tente de novo.');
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
