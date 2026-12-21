import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'core.dart';

/// Public relays in order of preference. They pass sealed packets along and
/// are run by other people. See PROTOCOL.md for how they were chosen.
const publicRelays = <String>[
  // Normally used. Each has a different operator.
  'wss://nos.lol',
  'wss://relay.primal.net',
  'wss://relay.nostr.com',
  'wss://offchain.pub',
  'wss://relay.ditto.pub',
  // Take over, in this order, when one above can't be reached.
  'wss://nostr.azzamo.net',
  'wss://relay.nostrfeed.com',
  'wss://relay.nostrmap.net',
  'wss://relay.dreamith.to',
  'wss://relay.shadowbip.com',
  'wss://nostr.bitcoiner.social',
  'wss://nostr.mom',
  'wss://bitcoiner.social',
  'wss://relay.nostr.wirednet.jp',
];

enum RelayState { off, waiting, hotspot, limit, connecting, blocked, on }

const _kind = 4275;

/// Real answers are a few kilobytes. Anything this long is an attack or a bug.
const _longest = 1 << 20;
int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// Phone hotspots look like ordinary Wi-Fi. These are the address ranges that
/// iPhones always use and that many Android phones use.
bool looksLikeHotspot(Iterable<String> addresses) => addresses.any((a) =>
    a.startsWith('172.20.10.') ||
    a.startsWith('192.168.42.') ||
    a.startsWith('192.168.43.'));

/// Counts what comes in before it is put together, so that a message without
/// an end can't fill the memory or pass the daily limit unnoticed.
class _Counted extends StreamView<Uint8List> implements Socket {
  final Socket _socket;
  _Counted(this._socket, bool Function(int) accept)
      : super(_socket.map((part) {
          if (!accept(part.length)) {
            _socket.destroy();
          }
          return part;
        }));
  @override
  Encoding get encoding => _socket.encoding;
  @override
  set encoding(Encoding value) => _socket.encoding = value;
  @override
  InternetAddress get address => _socket.address;
  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;
  @override
  int get port => _socket.port;
  @override
  int get remotePort => _socket.remotePort;
  @override
  Future<dynamic> get done => _socket.done;
  @override
  void add(List<int> data) => _socket.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _socket.addError(error, stackTrace);
  @override
  Future<dynamic> addStream(Stream<List<int>> stream) =>
      _socket.addStream(stream);
  @override
  void write(Object? object) => _socket.write(object);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _socket.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);
  @override
  void writeln([Object? object = '']) => _socket.writeln(object);
  @override
  Future<dynamic> flush() => _socket.flush();
  @override
  Future<dynamic> close() => _socket.close();
  @override
  void destroy() => _socket.destroy();
  @override
  bool setOption(SocketOption option, bool enabled) =>
      _socket.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) =>
      _socket.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
}

class _Link {
  final String url;
  WebSocket? socket;
  bool opening = false;
  int fails = 0, refusals = 0;

  /// Bytes since the last complete message. A proxied connection can't be
  /// counted on the way in.
  int unread = 0;
  bool counted = false;
  DateTime next = DateTime.fromMillisecondsSinceEpoch(0);

  /// Labels currently asked for, and whether stored packets have all arrived.
  String asked = '';
  bool caughtUp = false;
  final seen = <String>{};
  int page = 0, fresh = 0, oldest = 0;

  final posted = <String>{};
  final refused = <String>{};
  final checked = <String>{};
  final waiting = <String, (String, DateTime)>{};
  List<String> checking = [];
  DateTime checkedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime quietUntil = DateTime.fromMillisecondsSinceEpoch(0);
  _Link(this.url);

  void reset() {
    socket = null;
    unread = 0;
    asked = '';
    caughtUp = false;
    seen.clear();
    waiting.clear();
    checking = [];
  }
}

/// Leaves labelled packets on public relays and collects the ones for us.
/// Only runs on internet access the system says is not mobile data.
class Relays {
  final dynamic Function(Json) core;

  /// Called after a personal packet arrived and needs saving.
  final void Function() arrived;
  final List<_Link> _links;
  final int target, dailyLimit;
  final Future<List<String>> Function() addresses;
  final Random _random = Random();

  bool enabled = false;
  bool _online = false, _hotspot = false;
  DateTime? _since;
  DateTime _looked = DateTime.fromMillisecondsSinceEpoch(0);
  List<String> _labels = [], _outbox = [];
  bool _stale = true, _looking = false;

  /// Per relay: when we were last caught up, the last complete check and how
  /// many labels that covered. Saved so a restart doesn't fetch a week again.
  Map<String, List<int>> synced;

  /// The day number and the bytes used on it.
  int day, bytes;

  /// When a relay was last reached.
  int reached;

  Relays({
    required this.core,
    required this.arrived,
    List<String> urls = publicRelays,
    this.target = 5,
    this.dailyLimit = 25 * 1000 * 1000,
    this.addresses = localAddresses,
    Map<String, List<int>>? synced,
    this.day = 0,
    this.bytes = 0,
    this.reached = 0,
  })  : _links = urls.map(_Link.new).toList(),
        synced = synced ?? {};

  static Future<List<String>> localAddresses() async {
    try {
      final all =
          await NetworkInterface.list(type: InternetAddressType.IPv4);
      return [
        for (final i in all)
          for (final a in i.addresses) a.address
      ];
    } catch (_) {
      return [];
    }
  }

  bool get _allowed => enabled && _online && !_hotspot && bytes < dailyLimit;
  int get connected => _links.where((l) => l.socket != null).length;
  RelayState get state {
    if (!enabled) {
      return RelayState.off;
    }
    if (!_online) {
      return RelayState.waiting;
    }
    if (_hotspot) {
      return RelayState.hotspot;
    }
    if (bytes >= dailyLimit) {
      return RelayState.limit;
    }
    if (connected > 0) {
      return RelayState.on;
    }
    final since = _since;
    return since != null && DateTime.now().difference(since).inSeconds > 40
        ? RelayState.blocked
        : RelayState.connecting;
  }

  set online(bool value) {
    if (value == _online) {
      return;
    }
    _online = value;
    _looked = DateTime.fromMillisecondsSinceEpoch(0);
    if (value) {
      // A new network deserves a new try with every relay.
      for (final l in _links) {
        l.fails = 0;
        l.next = DateTime.fromMillisecondsSinceEpoch(0);
      }
    } else {
      _closeAll();
    }
  }

  /// Something was sent or paired, so look at the queue again straight away.
  void poke() => _stale = true;

  void close() {
    enabled = false;
    _closeAll();
  }

  void _closeAll() {
    _since = null;
    for (final l in _links) {
      final socket = l.socket;
      l.reset();
      socket?.close().ignore();
    }
  }

  Future<void> _look() async {
    _looked = DateTime.now();
    _hotspot = looksLikeHotspot(await addresses());
    if (_hotspot) {
      _closeAll();
    }
  }

  int _ticks = 0;
  Future<void> tick() async {
    _ticks++;
    final today = _now() ~/ 86400;
    if (day != today) {
      day = today;
      bytes = 0;
    }
    if (!enabled || !_online) {
      _closeAll();
      return;
    }
    if (_looking) {
      return; // Don't connect before we know what kind of network this is.
    }
    if (DateTime.now().difference(_looked).abs().inSeconds >= 60) {
      _looking = true;
      try {
        await _look();
      } finally {
        _looking = false;
      }
    }
    if (!_allowed) {
      _closeAll();
      return;
    }
    _since ??= DateTime.now();
    if (_stale || _ticks % 5 == 0) {
      _stale = false;
      _labels = (core({'op': 'labels'}) as List).cast<String>();
      _outbox = (core({'op': 'outbox'}) as List).cast<String>();
    }
    // One connection is enough to show that it works until there are friends
    // to hear from or packets to pass on.
    final want = _labels.isEmpty && _outbox.isEmpty ? 1 : target;
    int active = _links.where((l) => l.socket != null || l.opening).length;
    final now = DateTime.now();
    for (final l in _links) {
      if (active >= want) {
        break;
      }
      if (l.socket == null && !l.opening && !l.next.isAfter(now)) {
        active++;
        _open(l).ignore();
      }
    }
    for (final l in _links) {
      if (l.socket != null) {
        _subscribe(l);
        _post(l);
      }
    }
  }

  bool _count(_Link l, int length) {
    bytes += length;
    l.unread += length;
    if (l.unread > _longest) {
      l.fails = max(l.fails, 6);
      return false;
    }
    return bytes < dailyLimit;
  }

  Future<ConnectionTask<Socket>> _connect(
      _Link l, Uri uri, String? proxy, int? proxyPort) async {
    l.unread = 0;
    l.counted = proxy == null;
    if (proxy != null) {
      return Socket.startConnect(proxy, proxyPort!);
    }
    final secure = uri.isScheme('https');
    // Zero when the address of a relay doesn't name a port.
    final port = uri.port != 0 ? uri.port : (secure ? 443 : 80);
    final ConnectionTask<Socket> task = secure
        ? await SecureSocket.startConnect(uri.host, port)
        : await Socket.startConnect(uri.host, port);
    return ConnectionTask.fromSocket<Socket>(
        task.socket.then((s) => _Counted(s, (length) => _count(l, length))),
        task.cancel);
  }

  Future<void> _open(_Link l) async {
    l.opening = true;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..connectionFactory =
          (uri, proxy, proxyPort) => _connect(l, uri, proxy, proxyPort);
    WebSocket? socket;
    try {
      WebSocket.userAgent = 'HopFerry';
      // A few compressed bytes can unpack to gigabytes.
      final pending = WebSocket.connect(l.url,
          customClient: client, compression: CompressionOptions.compressionOff);
      socket = await pending.timeout(const Duration(seconds: 15), onTimeout: () {
        pending.then((late) => late.close()).ignore();
        throw TimeoutException(l.url);
      });
    } catch (_) {
      _fail(l);
    } finally {
      l.opening = false;
      client.close();
    }
    if (socket == null) {
      return;
    }
    if (!_allowed) {
      socket.close().ignore();
      return;
    }
    l.reset();
    final open = l.socket = socket;
    reached = _now();
    open.pingInterval = const Duration(seconds: 55);
    final opened = DateTime.now();
    void ended() {
      if (l.socket != open) {
        return;
      }
      l.reset();
      // A relay that stayed up for a while gets a quick reconnect.
      if (DateTime.now().difference(opened).inMinutes >= 2) {
        l.fails = 0;
      }
      _fail(l);
    }

    open.listen((data) {
      if (l.socket == open) {
        _receive(l, data);
      }
    }, onDone: ended, onError: (_) => ended(), cancelOnError: true);
    _subscribe(l);
  }

  void _fail(_Link l) {
    final seconds = min(900, 5 << min(l.fails++, 8));
    l.next = DateTime.now()
        .add(Duration(seconds: seconds + _random.nextInt(seconds)));
  }

  void _send(_Link l, List<dynamic> message) {
    final text = jsonEncode(message);
    bytes += text.length;
    try {
      l.socket?.add(text);
    } catch (_) {/* The close handler takes care of it. */}
  }

  void _subscribe(_Link l) {
    final key = _labels.join();
    if (key == l.asked) {
      if (l.caughtUp && _ticks % 60 == 0) {
        synced[l.url]?[0] = _now();
      }
      return;
    }
    l.asked = key;
    l.caughtUp = false;
    if (_labels.isEmpty) {
      _send(l, ['CLOSE', 'in']);
      return;
    }
    l.page = l.fresh = 0;
    l.oldest = _now();
    // A new friend or a new day means asking for everything once.
    final last = synced[l.url];
    final recent = last != null &&
        last.length == 3 &&
        last[0] > 0 &&
        last[2] == _labels.length &&
        _now() - last[1] < 86400;
    _send(l, [
      'REQ',
      'in',
      {
        'kinds': [_kind],
        '#t': _labels,
        'limit': 500,
        // Clocks disagree, so overlap with what we already have.
        if (recent) 'since': last[0] - 7200,
      }
    ]);
    if (!recent) {
      synced[l.url] = [0, _now(), _labels.length];
    }
  }

  void _post(_Link l) {
    final now = DateTime.now();
    bool ignored(DateTime sent) => now.difference(sent).abs().inSeconds > 30;
    if (l.waiting.values.any((sent) => ignored(sent.$2)) ||
        l.checking.isNotEmpty && ignored(l.checkedAt)) {
      // No answer. Repeating it every time would use up the daily limit.
      l.waiting.removeWhere((_, sent) => ignored(sent.$2));
      l.checking = [];
      l.quietUntil = now.add(const Duration(minutes: 5));
    }
    if (l.checking.isNotEmpty || now.isBefore(l.quietUntil)) {
      return;
    }
    final busy = {for (final sent in l.waiting.values) sent.$1};
    final open = _outbox.where((id) =>
        !l.posted.contains(id) &&
        !l.refused.contains(id) &&
        !busy.contains(id));
    // A carrier may only pass through Wi-Fi briefly, but don't flood relays.
    final next = open.where(l.checked.contains).take(3).toList();
    for (final id in next) {
      final event = core({'op': 'event', 'arg': id});
      if (event == null) {
        l.refused.add(id); // Delivered or expired in the meantime.
        continue;
      }
      l.waiting[event['id']] = (id, now);
      _send(l, ['EVENT', event]);
    }
    if (next.isNotEmpty) {
      return;
    }
    // Another carrier may already have left the same packet here.
    final ask = open.take(20).toList();
    if (ask.isNotEmpty) {
      l.checking = ask;
      l.checkedAt = now;
      _send(l, [
        'REQ',
        'have',
        {
          'kinds': [_kind],
          '#x': ask,
          'limit': 40
        }
      ]);
    }
  }

  void _receive(_Link l, dynamic data) {
    l.unread = 0;
    if (data is! String) {
      return;
    }
    if (!l.counted) {
      bytes += data.length;
    }
    if (bytes >= dailyLimit) {
      _closeAll();
      return;
    }
    if (data.length > 8192) {
      return;
    }
    try {
      final m = jsonDecode(data);
      if (m is! List || m.length < 2) {
        return;
      }
      switch (m[0]) {
        case 'EVENT' when m[1] == 'have':
          // Checked against the content, so a false claim is ignored.
          final id = core({'op': 'identify', 'event': m[2]});
          if (l.checking.contains(id)) {
            l.posted.add(id);
          }
        case 'EVENT':
          _accept(l, m[2]);
        case 'EOSE' when m[1] == 'have':
          l.checked.addAll(l.checking);
          l.checking = [];
          _send(l, ['CLOSE', 'have']);
        case 'EOSE':
          _more(l);
        case 'OK':
          final sent = l.waiting.remove(m[1]);
          if (sent != null) {
            _answer(l, sent.$1, m[2] == true, m.length > 3 ? '${m[3]}' : '');
          }
        case 'CLOSED' when m[1] == 'in':
          // This relay won't let us collect. Use another one for a while.
          l.fails = max(l.fails, 6);
          l.socket?.close().ignore();
      }
    } catch (_) {
      // Relays are untrusted. Skip anything we can't understand.
    }
  }

  void _accept(_Link l, dynamic event) {
    if (event is! Json || event['id'] is! String || !l.seen.add(event['id'])) {
      return;
    }
    if (l.seen.length > 20000) {
      l.seen.clear();
    }
    l.page++;
    l.fresh++;
    if (event['created_at'] is int) {
      l.oldest = min(l.oldest, event['created_at'] as int);
    }
    if (core({'op': 'arrive', 'event': event}) == true) {
      _stale = true;
      arrived();
    }
  }

  // Relays return the newest packets first and may cut a long list short.
  void _more(_Link l) {
    if (l.caughtUp) {
      return;
    }
    if (l.page >= 90 && l.fresh > 0) {
      l.page = l.fresh = 0;
      _send(l, [
        'REQ',
        'older',
        {
          'kinds': [_kind],
          '#t': _labels,
          'limit': 500,
          'until': l.oldest
        }
      ]);
      return;
    }
    l.caughtUp = true;
    _send(l, ['CLOSE', 'older']);
    synced[l.url]?[0] = _now();
  }

  void _answer(_Link l, String id, bool accepted, String reason) {
    if (accepted || reason.startsWith('duplicate')) {
      l.posted.add(id);
      l.refusals = 0;
    } else if (reason.startsWith('rate-limited') ||
        reason.startsWith('error')) {
      l.quietUntil = DateTime.now().add(const Duration(minutes: 5));
    } else {
      l.refused.add(id);
      if (++l.refusals >= 3) {
        // It doesn't want our packets. Don't keep asking.
        l.refusals = 0;
        l.quietUntil = DateTime.now().add(const Duration(hours: 1));
      }
    }
  }

  /// How many relays hold a packet. Used by tests.
  int copies(String id) => _links.where((l) => l.posted.contains(id)).length;
}
