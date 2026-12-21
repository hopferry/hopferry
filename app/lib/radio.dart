import 'dart:convert';
import 'dart:typed_data';
import 'package:universal_ble/universal_ble.dart';

const service = '5ef70ac2-a406-4b03-b3d7-347e8939fad1';
const channel = 'd1500045-ae89-4e60-bd25-47406421b147';
typedef Packet = Map<String, dynamic>;

// A short exchange begins with the newest envelopes. Alternate with the
// rotating backlog so less recent messages still get a chance to travel.
class Burst {
  final List<Packet> packets;
  final frames = <Uint8List>[];
  Uint8List last = Uint8List(0);
  Burst(this.packets);
  Uint8List take(int capacity) {
    if (frames.isEmpty && packets.isNotEmpty) {
      final bytes = utf8.encode(jsonEncode(packets.removeAt(0)));
      final size = capacity - 1;
      for (int i = 0; i < bytes.length; i += size) {
        final end = (i + size).clamp(0, bytes.length);
        frames.add(Uint8List.fromList([
          (i ~/ size) | (end == bytes.length ? 128 : 0),
          ...bytes.sublist(i, end)
        ]));
      }
    }
    return last = frames.isEmpty ? Uint8List(0) : frames.removeAt(0);
  }
}

/// What is left of a value when a device with small packets reads it in parts.
Uint8List remainder(Uint8List value, int offset) =>
    value.sublist(offset.clamp(0, value.length));

class Assembly {
  final bytes = <int>[];
  int index = 0;
  Packet? accept(Uint8List chunk) {
    if (chunk.isEmpty) {
      return null;
    }
    final seq = chunk.first & 127;
    if (seq == 0) {
      index = 0;
      bytes.clear();
    }
    if (seq != index || bytes.length + chunk.length > 2200) {
      return null;
    }
    index++;
    bytes.addAll(chunk.skip(1));
    if (chunk.first < 128) {
      return null;
    }
    index = -1;
    try {
      final packet = jsonDecode(utf8.decode(bytes));
      return packet is Packet ? packet : null;
    } on FormatException {
      return null;
    }
  }
}

class Radio {
  final List<Packet> Function() batch;
  final void Function(String, Packet?) encounter;
  Radio(this.batch, this.encounter);
  final _active = <String>{};
  final _recent = <String, DateTime>{};
  final _out = <String, Burst>{};
  final _in = <String, Assembly>{};
  bool scanning = false, advertising = false, starting = false;

  /// Scans less often while HopFerry is out of sight, to save battery.
  bool saving = false;
  bool _watching = false, _served = false;
  DateTime _tuned = DateTime.fromMillisecondsSinceEpoch(0);
  static const limit = Duration(seconds: 4);
  Future<void> start({bool ask = false}) async {
    if (starting || scanning) {
      return;
    }
    starting = true;
    try {
      UniversalBle.queueType = QueueType.perDevice;
      UniversalBle.timeout = limit;
      if (ask) {
        await UniversalBle.requestPermissions();
      } else if (!await UniversalBle.hasPermissions()) {
        return;
      }
      UniversalBle.onScanResult = (peer) {
        _visit(peer.deviceId);
      };
      if (!_watching) {
        _watching = true;
        UniversalBle.onAvailabilityChange = _available;
      }
      await _scan();
      scanning = true;
      if (_served) {
        try {
          // Switching Bluetooth off and on can leave the old copy registered.
          await UniversalBlePeripheral.clearServices();
        } catch (_) {}
      }
      _served = true;
      UniversalBlePeripheral.setReadRequestHandlers(
          (id, characteristic, offset, value) {
        if (offset == 0) {
          encounter(id, null);
          if (!_out.containsKey(id) && _out.length >= 32) {
            _out.remove(_out.keys.first);
          }
          final send = _out.putIfAbsent(id, () => Burst(batch()));
          if (send.take(480).isEmpty) {
            _out.remove(id);
          }
        }
        return PeripheralReadRequestResult(
            offset: offset,
            value: remainder(_out[id]?.last ?? Uint8List(0), offset));
      });
      UniversalBlePeripheral.setWriteRequestHandlers(
          (id, characteristic, offset, value) {
        if (value != null) {
          if (!_in.containsKey(id) && _in.length >= 32) {
            _in.remove(_in.keys.first);
          }
          encounter(id, _in.putIfAbsent(id, Assembly.new).accept(value));
        }
        return PeripheralWriteRequestResult();
      });
      await UniversalBlePeripheral.addService(
          BlePeripheralService(uuid: service, primary: true, characteristics: [
        BlePeripheralCharacteristic(uuid: channel, properties: [
          CharacteristicProperty.read,
          CharacteristicProperty.write
        ], permissions: [
          PeripheralAttributePermission.readable,
          PeripheralAttributePermission.writeable
        ])
      ]));
      await UniversalBlePeripheral.startAdvertising(services: [service]);
      advertising = true;
    } catch (_) {
      // A scanner can still exchange in both directions with advertising peers.
    } finally {
      starting = false;
    }
  }

  Future<void> _scan() => UniversalBle.startScan(
      scanFilter: ScanFilter(withServices: [service]),
      platformConfig: PlatformConfig(
          android: AndroidOptions(
              scanMode: saving
                  ? AndroidScanMode.balanced
                  : AndroidScanMode.lowLatency,
              requestLocationPermission: false)));

  void _available(AvailabilityState state) {
    if (state == AvailabilityState.poweredOn) {
      start();
    } else if (state == AvailabilityState.poweredOff) {
      scanning = advertising = false;
    }
  }

  // Android limits how often a scan may restart, so changes are spaced out.
  Future<void> tune(bool save) async {
    if (save == saving || starting) {
      return;
    }
    if (!scanning) {
      saving = save;
      return;
    }
    final now = DateTime.now();
    if (now.difference(_tuned).abs().inSeconds < 15) {
      return;
    }
    _tuned = now;
    saving = save;
    starting = true;
    try {
      await UniversalBle.stopScan();
      await _scan();
    } catch (_) {
      scanning = false;
    } finally {
      starting = false;
    }
  }

  Future<void> _visit(String id) async {
    final now = DateTime.now();
    _recent.removeWhere((_, t) => now.difference(t).inSeconds >= 6);
    if (_active.length >= 3 ||
        _active.contains(id) ||
        _recent.containsKey(id)) {
      return;
    }
    _active.add(id);
    try {
      await UniversalBle.connect(id, timeout: limit);
      await UniversalBle.discoverServices(id);
      encounter(id, null);
      int mtu = 23;
      try {
        mtu = await UniversalBle.requestMtu(id, 512);
      } catch (_) {}
      final outgoing = Burst(batch());
      final incoming = Assembly();
      final watch = Stopwatch()..start();
      bool reading = true;
      while (watch.elapsed < limit) {
        final frame = outgoing.take((mtu - 3).clamp(20, 480));
        if (frame.isNotEmpty) {
          await UniversalBle.write(id, service, channel, frame);
        }
        if (reading) {
          final response = await UniversalBle.read(id, service, channel);
          reading = response.isNotEmpty;
          encounter(id, incoming.accept(response));
        }
        if (frame.isEmpty && !reading) {
          break;
        }
      }
    } catch (_) {
      // Contact ended. Originals stay queued for the next encounter.
    } finally {
      try {
        await UniversalBle.disconnect(id, timeout: limit);
      } catch (_) {}
      _active.remove(id);
      _recent[id] = DateTime.now();
    }
  }
}
