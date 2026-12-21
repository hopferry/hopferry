// Entry point for .github/workflows/android-smoke.yml only. It joins with an
// invented name and turns on background helping, then opens the normal app.
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:hopferry/main.dart' as app;
import 'package:hopferry/network.dart';
import 'package:hopferry/settings.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class _Join extends Ferry {
  @override
  Future<void> connect({bool ask = true}) async {}
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await Settings.open();
  if (!settings.asked) {
    final ferry = _Join();
    await ferry.start();
    ferry.act('name', 'Marin');
    // Nobody holds this random code, so the packet means nothing to anyone.
    ferry.act('pair', '5a' * 16 + DateTime.now().microsecondsSinceEpoch.toRadixString(16).padLeft(32, '0'));
    await settings.help(background: true, autostart: true);
    settings.allowInternet(true);
    if (Platform.isAndroid) {
      // The scanner must work without the service that reports its usage.
      final camera = MobileScannerController();
      runApp(MaterialApp(home: MobileScanner(controller: camera)));
      await Future.delayed(const Duration(seconds: 12));
      debugPrint('SCANNER: ${camera.value.isRunning} ${camera.value.error}');
      runApp(const SizedBox());
      await camera.dispose();
    }
  }
  app.main();
}
