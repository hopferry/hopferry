import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'core.dart';
import 'settings.dart';

enum UpdateStep { ready, downloading, installing }

typedef Download = Future<void> Function(
    String url, File to, int size, void Function(double) progress);

/// Fetches a new version and hands it to Android or Windows to install.
/// Nothing is installed unless the release workflow signed the notice, and the
/// file has exactly the size and SHA-256 named in it. The core checks both.
class Updater extends ChangeNotifier {
  final Settings settings;
  final dynamic Function(Json) core;
  final Download fetch;
  final String platform;
  final Future<Directory> Function() temporary;
  Updater(this.settings,
      {this.core = invoke,
      this.fetch = download,
      this.temporary = getTemporaryDirectory,
      String? platform})
      : platform = platform ?? detect();

  UpdateStep step = UpdateStep.ready;
  double progress = 0;
  String? problem;
  File? _ready;
  String _readyFor = '';
  Timer? _stuck;

  /// Velopack keeps Update.exe in the folder above the running copy. A copy
  /// from the ZIP updates by running the installer instead.
  static String detect() {
    if (Platform.isAndroid) {
      return 'android';
    }
    final here = File(Platform.resolvedExecutable).parent;
    final sep = Platform.pathSeparator;
    final installed = File('${here.parent.path}${sep}Update.exe').existsSync() &&
        File('${here.path}${sep}sq.version').existsSync();
    return installed ? 'windows' : 'windows-setup';
  }

  void _set(UpdateStep to, [double done = 0]) {
    step = to;
    progress = done;
    notifyListeners();
  }

  void failed(String message) {
    _stuck?.cancel();
    problem = message;
    _set(UpdateStep.ready);
  }

  Json _check([String? path]) => core({
        'op': 'release',
        'release': settings.release,
        'platform': platform,
        'path': path,
      });

  Future<void> start() async {
    if (step != UpdateStep.ready) {
      return;
    }
    problem = null;
    final Json found;
    try {
      found = _check();
    } on FormatException {
      // A notice from before signed downloads, or nothing for this device.
      if (!await device('open')) {
        failed('Visit hopferry.github.io/hopferry to download it');
      }
      return;
    }
    if (!newer(found['version'], version)) {
      return;
    }
    try {
      var file = _ready;
      if (file == null || _readyFor != found['sha256'] || !file.existsSync()) {
        _set(UpdateStep.downloading);
        final dir = Directory('${(await temporary()).path}'
            '${Platform.pathSeparator}hopferry-update');
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
        dir.createSync(recursive: true);
        final name = Uri.parse(found['url']).pathSegments.last;
        file = File('${dir.path}${Platform.pathSeparator}$name');
        await fetch(found['url'], file, found['size'],
            (done) => _set(UpdateStep.downloading, done));
        try {
          _check(file.path);
        } on FormatException {
          file.deleteSync();
          rethrow;
        }
        _ready = file;
        _readyFor = found['sha256'];
      }
      _set(UpdateStep.installing, 1);
      final answer = await deviceChannel
          .invokeMethod<String>('install', {'path': file.path, 'kind': platform});
      if (answer == 'allow') {
        failed('Allow HopFerry to install apps, then tap Update now again.');
      } else if (answer != 'started') {
        failed('The update couldn’t start. Try again later.');
      } else {
        // Windows closes HopFerry now. Android may show its own question,
        // and says so if it is turned down.
        _stuck?.cancel();
        _stuck = Timer(const Duration(minutes: 2), () {
          if (step == UpdateStep.installing) {
            _set(UpdateStep.ready);
          }
        });
      }
    } on FormatException catch (e) {
      failed(e.message);
    } on PlatformException {
      failed('The update couldn’t start. Try again later.');
    } on MissingPluginException {
      failed('The update couldn’t start. Try again later.');
    } catch (_) {
      failed('The download stopped. Check the internet and try again.');
    }
  }

  @override
  void dispose() {
    _stuck?.cancel();
    super.dispose();
  }
}

Future<void> download(
    String url, File to, int size, void Function(double) progress) async {
  const wait = Duration(seconds: 30);
  final client = HttpClient()
    ..connectionTimeout = wait
    ..userAgent = 'HopFerry';
  try {
    final request = await client.getUrl(Uri.parse(url)).timeout(wait);
    final response = await request.close().timeout(wait);
    if (response.statusCode != 200) {
      throw const HttpException('Unexpected answer');
    }
    final sink = to.openWrite();
    var got = 0, shown = -1;
    try {
      await for (final chunk in response.timeout(wait)) {
        got += chunk.length;
        if (got > size) {
          throw const FormatException('The download was damaged. Try again');
        }
        sink.add(chunk);
        final percent = got * 100 ~/ size;
        if (percent != shown) {
          shown = percent;
          progress(got / size);
        }
      }
    } finally {
      await sink.close();
    }
  } finally {
    client.close(force: true);
  }
}
