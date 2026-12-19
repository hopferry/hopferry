import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

// Matches pubspec.yaml. A test keeps the two in step.
const version = '0.2.0';
const deviceChannel = MethodChannel('hopferry/device');

/// Asks the Android or Windows side to do something. False when it can't.
Future<bool> device(String method, [Object? arguments]) async {
  try {
    return await deviceChannel.invokeMethod<bool>(method, arguments) ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

bool newer(String candidate, String current) {
  final plain = RegExp(r'^\d{1,6}(\.\d{1,6}){2}$');
  if (!plain.hasMatch(candidate) || !plain.hasMatch(current)) {
    return false;
  }
  final a = candidate.split('.').map(int.parse).toList();
  final b = current.split('.').map(int.parse).toList();
  for (int i = 0; i < 3; i++) {
    if (a[i] != b[i]) {
      return a[i] > b[i];
    }
  }
  return false;
}

// The only time HopFerry uses the internet. It sends nothing about the person.
Future<String?> fetchLatest() async {
  const wait = Duration(seconds: 10);
  final client = HttpClient()
    ..connectionTimeout = wait
    ..userAgent = 'HopFerry';
  try {
    final request = await client
        .getUrl(Uri.parse('https://hopferry.github.io/hopferry/version.json'))
        .timeout(wait);
    request.followRedirects = false;
    final response = await request.close().timeout(wait);
    if (response.statusCode != 200) {
      return null;
    }
    final bytes = <int>[];
    await for (final chunk in response.timeout(wait)) {
      bytes.addAll(chunk);
      if (bytes.length > 4096) {
        return null;
      }
    }
    final found = jsonDecode(utf8.decode(bytes));
    return found is Map && found['version'] is String ? found['version'] : null;
  } catch (_) {
    return null; // Usually just offline. Another try follows later.
  } finally {
    client.close(force: true);
  }
}

class Settings extends ChangeNotifier {
  final File? file;
  final Future<String?> Function() fetch;
  Settings({this.file, this.fetch = fetchLatest});

  bool asked = false, background = false, autostart = false, updates = true;
  bool explained = false;

  /// False when the system won't honour the background or autostart choice.
  bool ready = true;
  String latest = '', skipped = '';
  DateTime checked = DateTime.fromMillisecondsSinceEpoch(0);
  bool _checking = false;
  Timer? _timer;

  bool get updateReady => updates && newer(latest, version);
  bool get showUpdate => updateReady && latest != skipped;

  static Future<Settings> open() async {
    final dir = await getApplicationSupportDirectory();
    return Settings(file: File('${dir.path}/settings.json'))..load();
  }

  void load() {
    try {
      final v = jsonDecode(file!.readAsStringSync()) as Map;
      asked = v['asked'] == true;
      background = v['background'] == true;
      autostart = background && v['autostart'] == true;
      updates = v['updates'] != false;
      explained = v['explained'] == true;
      latest = '${v['latest'] ?? ''}';
      skipped = '${v['skipped'] ?? ''}';
      final at = v['checked'];
      if (at is int) {
        checked = DateTime.fromMillisecondsSinceEpoch(at);
      }
    } catch (_) {/* First launch, or damaged preferences: use the defaults. */}
  }

  void _save() {
    final target = file;
    if (target != null) {
      try {
        File('${target.path}.new')
          ..writeAsStringSync(
              jsonEncode({
                'asked': asked,
                'background': background,
                'autostart': autostart,
                'updates': updates,
                'explained': explained,
                'latest': latest,
                'skipped': skipped,
                'checked': checked.millisecondsSinceEpoch,
              }),
              flush: true)
          ..renameSync(target.path);
      } on FileSystemException {/* The choice still applies until closing. */}
    }
    notifyListeners();
  }

  Future<void> apply() async {
    ready = await device(
        'mode', {'background': background, 'autostart': autostart});
    notifyListeners();
  }

  Future<void> help({required bool background, bool autostart = false}) async {
    final first = background && !this.background;
    asked = true;
    this.background = background;
    this.autostart = background && autostart;
    _save();
    if (first) {
      await device('askNotify');
    }
    await apply();
  }

  void later() {
    skipped = latest;
    _save();
  }

  void allowUpdates(bool on) {
    updates = on;
    _save();
    if (on) {
      check();
    }
  }

  void hidden() {
    if (!explained) {
      explained = true;
      _save();
      device('explain');
    }
  }

  // Checks at launch, then daily. A failed try is repeated every half hour.
  void watch() {
    check();
    _timer ??= Timer.periodic(const Duration(minutes: 30), (_) {
      if (DateTime.now().difference(checked).abs().inHours >= 24) {
        check();
      }
    });
  }

  Future<void> check() async {
    if (!updates || _checking) {
      return;
    }
    _checking = true;
    final found = await fetch();
    _checking = false;
    if (found != null && updates) {
      latest = found;
      checked = DateTime.now();
      _save();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
