import 'dart:async';
import 'radio.dart';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'settings.dart' show device;

typedef Json = Map<String, dynamic>;
final _lib = DynamicLibrary.open(
  Platform.isWindows ? 'hopferry.dll' : 'libhopferry.so',
);
final _call = _lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),
    Pointer<Utf8> Function(Pointer<Utf8>)>('hf_call');
final _free = _lib
    .lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>(
  'hf_free',
);
dynamic invoke(Json request) {
  final input = jsonEncode(request).toNativeUtf8();
  final output = _call(input);
  try {
    final result = jsonDecode(output.toDartString());
    if (result is Map && result['error'] != null) {
      throw FormatException(result['error']);
    }
    return result;
  } finally {
    malloc.free(input);
    _free(output);
  }
}

class Ferry extends ChangeNotifier {
  Json view = {};
  late File file;
  String? fault;
  RawDatagramSocket? socket;
  Timer? pulse;
  final peers = <String, DateTime>{};
  final session = Random.secure().nextInt(1 << 31).toRadixString(16);
  static const port = 42751;
  bool dirty = false;
  int received = 0;
  bool burstSent = false;
  int? _arrived;
  late final radio = Radio(batch, encounter);
  List<Json> batch() => (invoke({'op': 'batch'}) as List).cast<Json>();
  void encounter(String peer, Json? packet) {
    if (peers.length < 128 || peers.containsKey(peer)) {
      peers[peer] = DateTime.now();
    }
    if (packet != null && invoke({'op': 'receive', 'packet': packet}) == true) {
      dirty = true;
    }
  }

  void broadcast(RawDatagramSocket s, InternetAddress address, Json? packet) {
    s.send(
        utf8.encode(
            jsonEncode({'hf': 1, 'session': session, 'packet': packet})),
        address,
        port);
  }

  bool get onScreen => switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      };

  Future<void> bluetooth(bool ask) async {
    await radio.start(ask: ask);
    if (Platform.isAndroid) {
      await device('start');
    }
    notifyListeners();
  }

  Future<void> start() async {
    const storage = FlutterSecureStorage();
    final dir = await getApplicationSupportDirectory();
    file = File('${dir.path}/ferry.v1');
    final saved = file.existsSync() ? file.readAsStringSync() : null;
    var key = await storage.read(key: 'vault');
    if (key == null) {
      if (saved != null) {
        throw const FormatException('Missing device key');
      }
      final r = Random.secure();
      key = List.generate(
        32,
        (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await storage.write(key: 'vault', value: key);
    }
    view = invoke({'op': 'init', 'arg': key, 'saved': saved});
    persist();
    announce();
    if (view['name'] != '') {
      radio.saving = Platform.isAndroid && !onScreen;
      await connect(ask: onScreen);
    }
  }

  // The first count is the saved history. The system stays quiet when the
  // window is already in front.
  void announce() {
    final count =
        (view['messages'] as List).where((m) => m['mine'] != true).length;
    if (_arrived != null && count > _arrived!) {
      device('notify');
    }
    _arrived = count;
  }

  // Keeps the last second of arrivals when HopFerry is about to stop.
  void finish() {
    if (dirty) {
      persist();
    }
  }

  void persist() {
    try {
      final tmp = File('${file.path}.new');
      tmp.writeAsStringSync(invoke({'op': 'save'}), flush: true);
      tmp.renameSync(file.path);
      dirty = false;
      fault = null;
    } on FileSystemException {
      fault = 'Could not save changes. Check your storage.';
    }
  }

  void act(String op, [String arg = '', String? text]) {
    view = invoke({'op': op, 'arg': arg, 'text': text});
    persist();
    if (op == 'name' && socket == null) {
      connect();
    }
    notifyListeners();
  }

  Future<void> connect({bool ask = true}) async {
    unawaited(bluetooth(ask));
    if (socket != null) {
      return;
    }
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
      s.broadcastEnabled = true;
      socket = s;
      s.listen((event) {
        if (event != RawSocketEvent.read) {
          return;
        }
        final d = s.receive();
        if (d == null || d.data.length > 2200 || received++ >= 80) {
          return;
        }
        try {
          final v = jsonDecode(utf8.decode(d.data));
          if (v is! Map ||
              v['hf'] != 1 ||
              v['session'] is! String ||
              v['session'] == session) {
            return;
          }
          final packet = v['packet'];
          if (packet != null && packet is! Json) {
            return;
          }
          final fresh = !peers.containsKey(d.address.address);
          encounter(d.address.address, packet);
          if (fresh && !burstSent && peers.length < 128) {
            burstSent = true;
            for (final item in batch()) {
              broadcast(s, InternetAddress('255.255.255.255'), item);
            }
          }
        } on SocketException {
          return;
        } on FormatException {
          return;
        }
      }, onError: (_) => disconnect());
    } on SocketException {
      disconnect();
    }
    pulse ??= Timer.periodic(const Duration(seconds: 1), (timer) {
      received = 0;
      burstSent = false;
      peers.removeWhere(
        (_, at) => DateTime.now().difference(at).inSeconds > 12,
      );
      if (dirty) {
        persist();
      }
      view = invoke({'op': 'view'});
      announce();
      notifyListeners();
      if (Platform.isAndroid) {
        radio.tune(!onScreen);
      }
      if (timer.tick % 30 == 0 && (socket == null || !radio.scanning)) {
        connect(ask: false);
      }
      final s = socket;
      if (s == null) {
        return;
      }
      final packet = invoke({'op': 'next'});
      if (packet == null && timer.tick % 3 != 0) {
        return;
      }
      try {
        broadcast(s, InternetAddress('255.255.255.255'), packet);
      } on SocketException {
        disconnect();
      }
    });
    notifyListeners();
  }

  void disconnect() {
    socket?.close();
    socket = null;

    notifyListeners();
  }

  @override
  void dispose() {
    pulse?.cancel();
    socket?.close();
    super.dispose();
  }
}
