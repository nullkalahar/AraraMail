import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/io.dart';

import '../auth/auth_service.dart';
import '../jmap/jmap_client.dart';

/// Tempo real com o app aberto: WebSocket JMAP (RFC 8887). O servidor avisa
/// com `StateChange` quando algo muda, e o app recarrega a lista.
/// Se cair, reconecta com espera crescente.
class PushService {
  final JmapClient client;
  final AuthService auth;
  final void Function() onChange;

  IOWebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _retry;
  int _attempt = 0;
  bool _running = false;

  PushService(this.client, this.auth, this.onChange);

  Future<void> start() async {
    if (_running) return;
    _running = true;
    await _connect();
  }

  Future<void> _connect() async {
    if (!_running) return;
    try {
      final s = await client.ensureSession();
      final url = s.webSocketUrl;
      final t = await auth.validTokens();
      if (url == null || t == null) return;
      final ch = IOWebSocketChannel.connect(
        Uri.parse(url),
        protocols: const ['jmap'],
        headers: {'Authorization': 'Bearer ${t.accessToken}'},
        pingInterval: const Duration(seconds: 45),
      );
      await ch.ready;
      _channel = ch;
      _attempt = 0;
      ch.sink.add(jsonEncode({
        '@type': 'WebSocketPushEnable',
        'dataTypes': ['Email', 'Mailbox'],
      }));
      _sub = ch.stream.listen(
        (msg) {
          try {
            final j = jsonDecode(msg as String) as Map<String, dynamic>;
            if (j['@type'] == 'StateChange') onChange();
          } catch (_) {}
        },
        onDone: _scheduleRetry,
        onError: (_) => _scheduleRetry(),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleRetry();
    }
  }

  void _scheduleRetry() {
    _sub?.cancel();
    _sub = null;
    _channel = null;
    if (!_running) return;
    _attempt++;
    final secs = [2, 5, 15, 30, 60][_attempt.clamp(1, 5) - 1];
    _retry?.cancel();
    _retry = Timer(Duration(seconds: secs), _connect);
  }

  Future<void> stop() async {
    _running = false;
    _retry?.cancel();
    await _sub?.cancel();
    await _channel?.sink.close();
    _channel = null;
  }
}
