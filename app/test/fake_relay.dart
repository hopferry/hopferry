import 'dart:convert';
import 'dart:io';

/// A pretend relay that keeps events in memory and follows the basic rules.
class FakeRelay {
  final HttpServer _server;
  final events = <Map<String, dynamic>>[];
  final _open = <WebSocket, Map<String, Map<String, dynamic>>>{};

  /// A reason to turn every packet away, or null to accept them.
  String? refuse;
  int posts = 0;
  bool prompt;
  FakeRelay._(this._server, this.prompt);

  String get url => 'ws://127.0.0.1:${_server.port}';
  int get clients => _open.length;

  static Future<FakeRelay> start({bool prompt = false, int port = 0}) async {
    final relay =
        FakeRelay._(await HttpServer.bind('127.0.0.1', port), prompt);
    relay._server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      relay._open[socket] = {};
      if (relay.prompt) {
        socket.add(jsonEncode(['AUTH', 'please']));
      }
      socket.listen((data) => relay._handle(socket, jsonDecode(data)),
          onDone: () => relay._open.remove(socket));
    });
    return relay;
  }

  bool _matches(Map<String, dynamic> filter, Map<String, dynamic> event) {
    bool tagged(String name) {
      final wanted = filter['#$name'] as List?;
      return wanted == null ||
          (event['tags'] as List)
              .any((t) => t[0] == name && wanted.contains(t[1]));
    }

    return (filter['kinds'] as List).contains(event['kind']) &&
        tagged('t') &&
        tagged('x') &&
        (filter['since'] == null || event['created_at'] >= filter['since']) &&
        (filter['until'] == null || event['created_at'] <= filter['until']);
  }

  void _handle(WebSocket socket, List message) {
    void send(List answer) => socket.add(jsonEncode(answer));
    switch (message[0]) {
      case 'REQ':
        _open[socket]?[message[1]] = message[2];
        // Cuts long answers short, as real relays do.
        for (final e in events.reversed
            .where((e) => _matches(message[2], e))
            .take(100)
            .toList()) {
          send(['EVENT', message[1], e]);
        }
        send(['EOSE', message[1]]);
      case 'CLOSE':
        _open[socket]?.remove(message[1]);
      case 'EVENT':
        posts++;
        final Map<String, dynamic> event = message[1];
        send(['OK', event['id'], refuse == null, refuse ?? '']);
        if (refuse != null) {
          return;
        }
        events.add(event);
        for (final client in _open.entries) {
          for (final sub in client.value.entries) {
            if (_matches(sub.value, event)) {
              client.key.add(jsonEncode(['EVENT', sub.key, event]));
            }
          }
        }
    }
  }

  Future<void> stop() async {
    for (final s in _open.keys.toList()) {
      await s.close();
    }
    await _server.close(force: true);
  }
}
