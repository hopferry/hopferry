// Entry point for .github/workflows/android-smoke.yml only. It joins with an
// invented name and turns on background helping, then opens the normal app.
import 'package:flutter/widgets.dart';
import 'package:hopferry/main.dart' as app;
import 'package:hopferry/network.dart';
import 'package:hopferry/settings.dart';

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
    await settings.help(background: true, autostart: true);
  }
  app.main();
}
