import "package:flutter/services.dart";
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hopferry/main.dart';
import 'package:hopferry/network.dart';

class LocalFerry extends Ferry {
  @override
  void persist() {}
  @override
  Future<void> connect() async {}
}

void main() {
  testWidgets(
      'Join, create a private invitation and navigate on phone and desktop',
      (tester) async {
    await tester.runAsync(() async {
      for (final entry in {
        "Jakarta": "fonts/PlusJakartaSans.ttf",
        "MaterialIcons": "fonts/MaterialIcons-Regular.otf"
      }.entries) {
        await (FontLoader(entry.key)..addFont(rootBundle.load(entry.value)))
            .load();
      }
    });
    final net = LocalFerry()..view = invoke({'op': 'init', 'arg': 'ab' * 32});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    final boundary = GlobalKey();
    await tester
        .pumpWidget(RepaintBoundary(key: boundary, child: HopFerry(net)));
    await tester.pump(const Duration(milliseconds: 400));
    if (Platform.environment.containsKey('HF_PREVIEW')) {
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File(Platform.environment['HF_PREVIEW']!)
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
    await tester.enterText(find.byType(TextField), 'Marin');
    await tester.tap(find.text('Join & help carry messages'));
    await tester.pump();
    expect(net.view['name'], 'Marin');
    await tester.tap(find.text('Add a friend'));
    await tester.pump();
    await tester.tap(find.text('Create an invitation'));
    await tester.pump();
    expect(net.view['code'].length, 64);
    expect(find.text('Copy code'), findsOneWidget);
    tester.view.physicalSize = const Size(1250, 780);
    await tester.pump();
    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.tap(find.text('Nearby'));
    await tester.pump();
    expect(find.text('Every phone and computer helps'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
