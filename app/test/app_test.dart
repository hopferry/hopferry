import "package:flutter/services.dart";
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hopferry/main.dart';
import 'package:hopferry/network.dart';
import 'package:hopferry/settings.dart';
import 'package:hopferry/update.dart';

class LocalFerry extends Ferry {
  @override
  void persist() {}
  @override
  Future<void> connect({bool ask = true}) async {}
}

class NewFriend extends LocalFerry {
  final asked = <String>[];
  @override
  void act(String op, [String arg = '', String? text]) {
    asked.add('$op $arg');
    if (op == 'remove') {
      view = {...view, 'friends': []};
    }
    notifyListeners();
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(deviceChannel,
        (call) async {
      calls.add(call);
      return true;
    });
  });

  test('The shown version matches the package', () {
    expect(File('pubspec.yaml').readAsStringSync(),
        contains('\nversion: $version+'));
  });

  test('Only a higher plain version counts as new', () {
    expect(newer('0.2.1', '0.2.0'), isTrue);
    expect(newer('0.10.0', '0.9.9'), isTrue);
    expect(newer('0.2.0', '0.2.0'), isFalse);
    expect(newer('0.1.9', '0.2.0'), isFalse);
    for (final odd in ['', '1', '1.0.0-beta', 'https://x.y', '1.0.0.0']) {
      expect(newer(odd, '0.2.0'), isFalse, reason: odd);
    }
  });

  test('Updates wait for internet, respect Later and can be switched off',
      () async {
    final dir = Directory.systemTemp.createTempSync('hopferry');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/settings.json');
    String? online;
    int tries = 0;
    Settings open() => Settings(
        file: file,
        fetch: () async {
          tries++;
          return online == null ? null : {'version': online};
        })
      ..load();
    final s = open();
    await s.check();
    expect(s.showUpdate, isFalse);
    expect(s.checked.millisecondsSinceEpoch, 0);
    online = '9.0.0';
    await s.check();
    expect(s.showUpdate, isTrue);
    s.later();
    expect(open().showUpdate, isFalse);
    expect(open().updateReady, isTrue);
    online = '9.0.1';
    await s.check();
    expect(open().showUpdate, isTrue);
    s.allowUpdates(false);
    tries = 0;
    await s.check();
    expect(tries, 0);
    expect(open().updateReady, isFalse);
  });

  test('Background choices are off until chosen and survive a restart',
      () async {
    final dir = Directory.systemTemp.createTempSync('hopferry');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/settings.json');
    final s = Settings(file: file)..load();
    expect([s.asked, s.background, s.autostart], [false, false, false]);
    await s.help(background: true, autostart: true);
    expect(calls.map((c) => c.method), ['askNotify', 'mode']);
    expect(calls.last.arguments, {'background': true, 'autostart': true});
    final again = Settings(file: file)..load();
    expect([again.asked, again.background, again.autostart], [true, true, true]);
    await again.help(background: false);
    expect(calls.last.arguments, {'background': false, 'autostart': false});
    again.hidden();
    again.hidden();
    expect(calls.where((c) => c.method == 'explain').length, 1);
    file.writeAsStringSync('damaged');
    expect((Settings(file: file)..load()).background, isFalse);
  });

  test('Only new messages from friends are announced', () {
    final net = LocalFerry();
    void show(List<bool> mine) {
      net.view = {
        'messages': [
          for (final m in mine) {'mine': m}
        ]
      };
      net.announce();
    }

    show([false, true]);
    expect(calls, isEmpty);
    show([false, true, true]);
    expect(calls, isEmpty);
    show([false, true, true, false]);
    expect(calls.single.method, 'notify');
  });

  testWidgets('A friend whose ID does not match can be turned away',
      (tester) async {
    final net = NewFriend()
      ..view = {
        ...invoke({'op': 'init', 'arg': 'cd' * 32}),
        'name': 'Marin',
        'friends': [
          {'id': 'f' * 32, 'name': 'Sam', 'me': false, 'them': false}
        ]
      };
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(HopFerry(net, Settings()));
    await tester.tap(find.text('Sam'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Confirm friend'), findsOneWidget);
    await tester.tap(find.textContaining('Remove'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(net.asked, ['remove ${'f' * 32}']);
    expect(find.text('Sam'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A friend can be removed, after a warning', (tester) async {
    final net = NewFriend()
      ..view = {
        ...invoke({'op': 'init', 'arg': 'cd' * 32}),
        'name': 'Marin',
        'friends': [
          {'id': 'f' * 32, 'name': 'Sam', 'me': true, 'them': true}
        ]
      };
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(HopFerry(net, Settings()));
    await tester.tap(find.text('Sam'));
    await tester.pump(const Duration(milliseconds: 400));
    Future<void> choose(String option) async {
      await tester.tap(find.byTooltip('Chat options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.pumpAndSettle();
    }

    await choose('Clear chat');
    expect(find.text('Clear this chat?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(net.asked, isEmpty);
    await choose('Clear chat');
    await tester.tap(find.widgetWithText(FilledButton, 'Clear chat'));
    await tester.pumpAndSettle();
    expect(net.asked, ['clear ${'f' * 32}']);
    await choose('Remove friend');
    expect(find.text('Remove Sam?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    // The empty harbour keeps moving, so it never settles.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(net.asked.last, 'remove ${'f' * 32}');
    expect(find.text('Sam'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('Updating', () {
    late Directory dir;
    late List<String> asked;
    late String answer;
    late int downloads;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('hopferry');
      asked = [];
      answer = 'started';
      downloads = 0;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(deviceChannel,
          (call) async {
        calls.add(call);
        return call.method == 'install' ? answer : true;
      });
    });
    tearDown(() => dir.deleteSync(recursive: true));
    const found = {
      'version': '9.0.0',
      'url': 'https://github.com/hopferry/hopferry/releases/download/v9/x.apk',
      'sha256': 'ab',
      'size': 4,
    };
    Updater make({bool damaged = false, bool signed = true}) => Updater(
          Settings(),
          platform: 'android',
          temporary: () async => dir,
          core: (request) {
            asked.add('${request['op']} ${request['platform']}');
            if (!signed) {
              throw const FormatException('This update isn’t signed');
            }
            final path = request['path'];
            if (path != null) {
              if (damaged || File(path).readAsStringSync() != 'apk!') {
                throw const FormatException('The download was damaged');
              }
            }
            return {...found};
          },
          fetch: (url, to, size, progress) async {
            downloads++;
            expect([url, size], [found['url'], 4]);
            to.writeAsStringSync('apk!');
            progress(.5);
            progress(1);
          },
        );

    test('installs only a checked download, and once', () async {
      final updater = make();
      final steps = <UpdateStep>[];
      updater.addListener(() => steps.add(updater.step));
      answer = 'allow';
      await updater.start();
      expect(steps.first, UpdateStep.downloading);
      expect(asked, ['release android', 'release android']);
      expect(updater.problem, contains('Allow HopFerry'));
      expect(updater.step, UpdateStep.ready);
      answer = 'started';
      await updater.start();
      expect(downloads, 1);
      expect(updater.step, UpdateStep.installing);
      final install = calls.lastWhere((c) => c.method == 'install');
      expect(install.arguments['kind'], 'android');
      expect(File(install.arguments['path']).readAsStringSync(), 'apk!');
      updater.failed('Cancelled');
      expect([updater.step, updater.problem], [UpdateStep.ready, 'Cancelled']);
      updater.dispose();
    });

    test('a damaged download is thrown away', () async {
      final updater = make(damaged: true);
      await updater.start();
      expect(updater.problem, 'The download was damaged');
      expect(calls.where((c) => c.method == 'install'), isEmpty);
      expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
    });

    test('an unsigned notice only opens the website', () async {
      final updater = make(signed: false);
      await updater.start();
      expect(downloads, 0);
      expect(calls.single.method, 'open');
    });
  });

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
    final settings = Settings();
    final net = LocalFerry()..view = invoke({'op': 'init', 'arg': 'ab' * 32});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    final boundary = GlobalKey();
    await tester
        .pumpWidget(RepaintBoundary(key: boundary, child: HopFerry(net, settings)));
    await tester.pump(const Duration(milliseconds: 400));
    Future<void> picture(String name) async {
      final path = Platform.environment['HF_PREVIEW'];
      if (path == null) {
        return;
      }
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$path/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    await picture('welcome');
    await tester.enterText(find.byType(TextField), 'Marin');
    await tester.tap(find.text('Join & help carry messages'));
    await tester.pump();
    expect(net.view['name'], 'Marin');
    expect(find.text('Keep helping when HopFerry is closed?'), findsOneWidget);
    await picture('helping');
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Keep helping'));
    await tester.pump(const Duration(milliseconds: 400));
    expect([settings.background, settings.autostart], [true, true]);
    expect(find.text('Keep helping when HopFerry is closed?'), findsNothing);
    expect(find.text('Reach friends further away'), findsOneWidget);
    await picture('internet');
    await tester.tap(find.text('Turn on'));
    await tester.pump(const Duration(milliseconds: 400));
    expect([settings.internet, settings.internetAsked], [true, true]);
    expect(calls.last.method, 'watch');
    expect(calls.last.arguments, {'on': true});
    expect(find.text('Reach friends further away'), findsNothing);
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
    settings.latest = '9.0.0';
    await tester.tap(find.text('Chats'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await picture('update');
    await tester.tap(find.text('Update now'));
    await tester.pump();
    expect(calls.last.method, 'open');
    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.text('A new HopFerry is ready'), findsNothing);
    tester.view.physicalSize = const Size(390, 1800);
    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Update to HopFerry 9.0.0'), findsOneWidget);
    await picture('settings');
    await tester.tap(find.text('Keep helping when closed'));
    await tester.pump(const Duration(milliseconds: 400));
    expect([settings.background, settings.autostart], [false, false]);
    await tester.tap(find.text('Reach friends further away'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.internet, isFalse);
    expect(calls.last.arguments, {'on': false});
    expect(tester.takeException(), isNull);
  });
}
