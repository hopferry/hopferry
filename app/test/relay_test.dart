import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopferry/core.dart';
import 'package:hopferry/relays.dart';

import 'fake_relay.dart';

/// A whole device without a screen. Every device loads its own copy of the
/// library, so they share nothing.
class Device {
  final Core core;
  final String name;
  late Relays relays;
  Timer? _timer;
  Device(this.core, this.name);

  static Future<Device> create(String name, Directory dir) async {
    final source = Platform.environment['LD_LIBRARY_PATH']!
        .split(':')
        .map((p) => File('$p/libhopferry.so'))
        .firstWhere((f) => f.existsSync());
    final copy = await source.copy('${dir.path}/$name.so');
    final core = Core(copy.path);
    core.call({'op': 'init', 'arg': name.codeUnitAt(0).toRadixString(16) * 32});
    core.call({'op': 'name', 'arg': name});
    return Device(core, name);
  }

  Json get view => core.call({'op': 'view'});
  List get texts => [for (final m in view['messages']) m['text']];
  String get id => view['id'];

  void goOnline(List<String> urls,
      {int limit = 25000000, List<String> addresses = const []}) {
    relays = Relays(
        core: core.call,
        arrived: () {},
        urls: urls,
        dailyLimit: limit,
        addresses: () async => addresses)
      ..enabled = true
      ..online = true;
    _timer = Timer.periodic(
        const Duration(milliseconds: 40), (_) => relays.tick().ignore());
  }

  void goOffline() {
    _timer?.cancel();
    relays.close();
  }

  /// A short Bluetooth meeting, in both directions.
  void meet(Device other) {
    for (final (from, to) in [(this, other), (other, this)]) {
      for (int i = 0; i < 4; i++) {
        for (final p in from.core.call({'op': 'batch'})) {
          to.core.call({'op': 'receive', 'packet': p});
        }
      }
    }
  }
}

Future<void> until(String what, bool Function() test, {int seconds = 15}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!test()) {
    if (DateTime.now().isAfter(end)) {
      fail('Timed out: $what');
    }
    await Future.delayed(const Duration(milliseconds: 30));
  }
}

void main() {
  late Directory dir;
  late List<FakeRelay> relays;
  late List<Device> devices;
  List<String> urls() => [for (final r in relays) r.url];
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('hopferry');
    relays = [for (int i = 0; i < 3; i++) await FakeRelay.start(prompt: i == 1)];
    devices = [];
    for (final name in ['Ana', 'Ben', 'Car']) {
      devices.add(await Device.create(name, dir));
    }
  });
  tearDown(() async {
    for (final d in devices) {
      d._timer?.cancel();
    }
    for (final r in relays) {
      await r.stop();
    }
    dir.deleteSync(recursive: true);
  });

  void befriendNearby(Device a, Device b) {
    a.core.call({'op': 'pair', 'arg': ''});
    b.core.call({'op': 'pair', 'arg': a.view['code']});
    for (int i = 0; i < 3; i++) {
      a.meet(b);
    }
    a.core.call({'op': 'confirm', 'arg': b.id});
    b.core.call({'op': 'confirm', 'arg': a.id});
    a.meet(b);
  }

  test('An offline message rides in a car, goes online and is confirmed',
      () async {
    final [ana, ben, car] = devices;
    befriendNearby(ana, ben);
    ana.core.call({'op': 'send', 'arg': ben.id, 'text': 'See you at the lake'});
    ana.meet(car);
    car.goOnline(urls());
    final List packets = car.core.call({'op': 'outbox'});
    await until('the car leaves everything on every relay',
        () => packets.every((p) => car.relays.copies(p) == 3));
    car.goOffline();
    expect('${relays.first.events}', isNot(contains('lake')));
    expect(car.view['messages'], isEmpty);

    // Ben only comes online after the car has gone.
    ben.goOnline(urls());
    await until('Ben receives it', () => ben.texts.isNotEmpty);
    await Future.delayed(const Duration(milliseconds: 500));
    expect(ben.texts, ['See you at the lake']);
    ana.goOnline(urls());
    await until('Ana sees the receipt',
        () => ana.view['messages'][0]['delivered'] == true);
  });

  test('Two friends pair and chat from far apart', () async {
    final [ana, ben, _] = devices;
    ana.goOnline(urls());
    ben.goOnline(urls());
    ana.core.call({'op': 'pair', 'arg': ''});
    ben.core.call({'op': 'pair', 'arg': ana.view['code']});
    await until('both see each other',
        () => ana.view['friends'].length + ben.view['friends'].length == 2);
    ana.core.call({'op': 'confirm', 'arg': ben.id});
    ben.core.call({'op': 'confirm', 'arg': ana.id});
    await until('both confirmed',
        () => ana.view['friends'][0]['them'] && ben.view['friends'][0]['them']);
    ana.core.call({'op': 'send', 'arg': ben.id, 'text': 'Hello'});
    await until('it arrives', () => ben.texts.contains('Hello'));
    ben.core.call({'op': 'send', 'arg': ana.id, 'text': 'Hi'});
    await until('a reply arrives', () => ana.texts.contains('Hi'));
  });

  test('Dead and refusing relays are passed over', () async {
    final [ana, ben, car] = devices;
    befriendNearby(ana, ben);
    final dead = relays[0].url;
    await relays[0].stop();
    relays[1].refuse = 'blocked: not welcome';
    final all = [dead, relays[1].url, relays[2].url];
    ana.core.call({'op': 'send', 'arg': ben.id, 'text': 'Still here'});
    ana.meet(car);
    car.goOnline(all);
    ben.goOnline(all);
    await until('it arrives anyway', () => ben.texts.contains('Still here'));
    await Future.delayed(const Duration(seconds: 1));
    // Two devices, each of which sends at most one small group.
    expect(relays[1].posts, lessThanOrEqualTo(6));
    relays.removeAt(0);
  });

  test('A second carrier does not post the same packet again', () async {
    final [ana, ben, car] = devices;
    befriendNearby(ana, ben);
    ana.core.call({'op': 'send', 'arg': ben.id, 'text': 'Once'});
    ana.meet(car);
    final packet = ana.core.call({'op': 'outbox'})[0];
    ana.goOnline(urls());
    await until('posted', () => ana.relays.copies(packet) == 3);
    await until('everything posted', () {
      final total = ana.core.call({'op': 'outbox'}).length;
      return relays.every((r) => r.events.length >= total);
    });
    ana.goOffline();
    final posts = relays.map((r) => r.posts).toList();
    car.goOnline(urls());
    await until('the car finds it', () => car.relays.copies(packet) == 3);
    expect(relays.map((r) => r.posts).toList(), posts);
  });

  test('A long backlog arrives in full', () async {
    final [ana, ben, _] = devices;
    befriendNearby(ana, ben);
    final relay = relays.first;
    for (int i = 0; i < 250; i++) {
      ana.core.call({'op': 'send', 'arg': ben.id, 'text': 'n$i'});
      final id = ana.core.call({'op': 'outbox'})[0];
      relay.events.add((ana.core.call({'op': 'event', 'arg': id}) as Json)
        ..['created_at'] = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 999 + i);
    }
    ben.goOnline([relay.url]);
    await until('all 250', () => ben.texts.length == 250);
    expect(ben.texts.toSet().length, 250);
  });

  test('Nothing connects on mobile data, hotspots or past the daily limit',
      () async {
    final [ana, ben, car] = devices;
    befriendNearby(ana, ben);
    ana.goOnline(urls(), addresses: ['172.20.10.3']);
    ben.goOnline(urls(), limit: 50);
    car.goOnline(urls());
    ana.core.call({'op': 'send', 'arg': ben.id, 'text': 'Wait'});
    await until('the car connects', () => car.relays.state == RelayState.on);
    await Future.delayed(const Duration(seconds: 1));
    expect(ana.relays.state, RelayState.hotspot);
    expect(ben.relays.state, RelayState.limit);
    expect([ana.relays.connected, ben.relays.connected], [0, 0]);
    car.relays.online = false;
    expect(car.relays.state, RelayState.waiting);
    await until('every connection closes',
        () => relays.every((r) => r.clients == 0));
    await Future.delayed(const Duration(milliseconds: 500));
    expect(relays.every((r) => r.clients == 0), isTrue);
    car.relays.online = true;
    await until('it comes back', () => car.relays.state == RelayState.on);
    expect(looksLikeHotspot(['192.168.1.20', '10.0.0.4']), isFalse);
  });

  // Leaves a few sealed test packets on the real relays, so only on request.
  test('The car journey works through the real public relays', () async {
    final [ana, ben, car] = devices;
    befriendNearby(ana, ben);
    ana.core.call({'op': 'send', 'arg': ben.id, 'text': 'Test'});
    ana.meet(car);
    final List packets = car.core.call({'op': 'outbox'});
    car.goOnline(publicRelays);
    await until('three relays or more hold every packet',
        () => packets.every((p) => car.relays.copies(p) >= 3),
        seconds: 90);
    printOnFailure('connected ${car.relays.connected}');
    car.goOffline();
    final watch = Stopwatch()..start();
    ben.goOnline(publicRelays);
    await until('Ben receives it', () => ben.texts.isNotEmpty, seconds: 60);
    final arrived = watch.elapsedMilliseconds;
    ana.goOnline(publicRelays);
    await until('Ana sees the receipt',
        () => ana.view['messages'][0]['delivered'] == true,
        seconds: 90);
    // ignore: avoid_print
    print('LIVE: collected after $arrived ms, receipt after '
        '${watch.elapsedMilliseconds} ms, ${ben.relays.bytes} bytes');
    expect(ben.texts, ['Test']);
  },
      skip: !Platform.environment.containsKey('HF_LIVE'),
      timeout: const Timeout(Duration(minutes: 5)));

  // Compressed, this would be tiny and slip through.
  test('A relay that sends far too much is cut off', () async {
    final server = await HttpServer.bind('127.0.0.1', 0);
    int visits = 0;
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      visits++;
      socket.done.ignore();
      socket.listen((_) {}, onError: (_) {});
      await Future.delayed(const Duration(milliseconds: 500));
      socket.add('x' * (8 << 20));
    });
    final car = devices[2]..goOnline(['ws://127.0.0.1:${server.port}']);
    await until('connected', () => car.relays.connected == 1);
    await until('cut off', () => car.relays.connected == 0);
    expect(car.relays.bytes, inInclusiveRange(1 << 20, 4 << 20));
    await Future.delayed(const Duration(seconds: 1));
    expect(visits, 1);
    car.goOffline();
    await server.close(force: true);
  });

  test('Nonsense from a relay is harmless', () async {
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      for (final junk in [
        'x',
        '{}',
        '[]',
        '["EVENT"]',
        '["EVENT","in"]',
        '["EVENT","in",{"id":1}]',
        '["EVENT","in",{"id":"a","kind":4275,"tags":7,"content":null}]',
        '["OK"]',
        '["OK",null,true]',
        '["EOSE",3]',
        '["EVENT","in",{"id":"b","created_at":-1,"kind":4275,"tags":[["t","z"],["expiration","-4"]],"content":"zz"}]',
      ]) {
        socket.add(junk);
      }
      socket.add([1, 2, 3]);
      socket.listen((_) {});
    });
    final car = devices[2]..goOnline(['ws://127.0.0.1:${server.port}']);
    await until('connected', () => car.relays.connected == 1);
    await Future.delayed(const Duration(milliseconds: 500));
    expect(car.relays.connected, 1);
    expect(car.view['messages'], isEmpty);
    car.goOffline();
    await server.close(force: true);
  });
}
