import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'harbour.dart';
import 'network.dart';
import 'relays.dart';
import 'settings.dart';
import 'update.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await Settings.open();
  final ferry = Ferry();
  final updater = Updater(settings);
  deviceChannel.setMethodCallHandler((call) async {
    if (call.method == 'updateFailed') {
      updater.failed('${call.arguments ?? 'The update didn’t finish'}');
    } else if (call.method == 'hidden') {
      settings.hidden();
    } else if (call.method == 'network') {
      ferry.relays.online = call.arguments == true;
    } else if (call.method == 'quit') {
      try {
        settings.note();
        ferry.finish();
      } finally {
        device('exit');
      }
    }
  });
  await settings.apply();
  settings.attach(ferry.relays);
  await board(ferry, settings, updater);
  settings.watch();
}

// The engine can outlive the screen, so a failed start needs its own retry.
Future<void> board(Ferry ferry, Settings settings, Updater updater) async {
  try {
    await ferry.start();
  } catch (_) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Could not open your private chats.'),
                gap,
                FilledButton(
                  onPressed: () => board(ferry, settings, updater),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return;
  }
  runApp(HopFerry(ferry, settings, updater: updater));
}

const ocean = Color(0xff4156e8);

class HopFerry extends StatelessWidget {
  final Ferry ferry;
  final Settings settings;
  final Updater? updater;
  const HopFerry(this.ferry, this.settings, {super.key, this.updater});
  ThemeData theme(Brightness b) {
    final colors = ColorScheme.fromSeed(seedColor: ocean, brightness: b);
    return ThemeData(
      fontFamily: "Jakarta",
      colorScheme: colors,
      scaffoldBackgroundColor: b == Brightness.light
          ? const Color(0xfff6f7fc)
          : const Color(0xff101326),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ocean,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 54),
          textStyle: const TextStyle(
              fontFamily: "Jakarta", fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainerHighest.withAlpha(120),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'HopFerry',
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        home: Home(ferry, settings, updater ?? Updater(settings)),
      );
}

const gap = SizedBox(height: 16);
const large = TextStyle(
  fontWeight: FontWeight.w900,
  fontSize: 31,
  letterSpacing: -1.2,
);
const strong = TextStyle(fontWeight: FontWeight.w700, fontSize: 17);
const destinations = ['Chats', 'Friends', 'Nearby', 'Settings'];
const icons = [
  Icons.forum_rounded,
  Icons.people_rounded,
  Icons.radar_rounded,
  Icons.settings_rounded,
];

class Home extends StatefulWidget {
  final Ferry ferry;
  final Settings settings;
  final Updater updater;
  const Home(this.ferry, this.settings, this.updater, {super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  Ferry get net => widget.ferry;
  Settings get settings => widget.settings;
  Updater get updater => widget.updater;
  Json get data => net.view;
  List get friends => data['friends'];
  final input = TextEditingController(),
      draft = TextEditingController(),
      code = TextEditingController();
  int tab = 0;
  bool adding = false;
  bool startToo = false;
  String? selected;
  int before = 0;
  @override
  void dispose() {
    input.dispose();
    draft.dispose();
    code.dispose();
    super.dispose();
  }

  void act(String op, [String arg = '', String? text]) {
    try {
      net.act(op, arg, text);
      if (op == 'send') {
        draft.clear();
      }
    } on FormatException catch (e) {
      toast(e.message);
    }
  }

  void toast(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
  void go(int i) => setState(() {
        tab = i;
        selected = null;
        adding = false;
        draft.clear();
      });
  void add() => setState(() {
        adding = true;
        before = data['paired'];
        selected = null;
        code.clear();
      });
  Widget panel(List<Widget> items) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: items,
          ),
        ),
      );
  Widget title(String s) => Text(s, style: large);
  Widget brand() => const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.directions_boat_filled_rounded, color: ocean, size: 32),
          SizedBox(width: 9),
          Text(
            'HopFerry',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w900,
              letterSpacing: -1,
            ),
          ),
        ],
      );
  Widget button(String s, IconData icon, VoidCallback tap) =>
      FilledButton.icon(onPressed: tap, icon: Icon(icon), label: Text(s));
  Widget welcome() => panel([
        brand(),
        gap,
        const Harbour(),
        gap,
        title('Hello, neighbour.'),
        gap,
        const Text(
          'Chat without internet. Everyone helps by carrying private messages for others. Only the people chatting can read them.',
          style: TextStyle(fontSize: 16, height: 1.45),
        ),
        gap,
        TextField(
          controller: input,
          maxLength: 32,
          decoration: const InputDecoration(
            labelText: 'What should friends call you?',
            prefixIcon: Icon(Icons.face_rounded),
          ),
        ),
        gap,
        button('Join & help carry messages', Icons.arrow_forward_rounded, () {
          if (input.text.trim().isEmpty) {
            toast('Enter your name first');
            return;
          }
          act('name', input.text.trim());
        }),
        gap,
        const Text(
          'Allow Bluetooth to meet nearby devices, even without Wi-Fi. You choose whether HopFerry keeps helping after you close it.\n\nHopFerry is new and few people use it yet, so messages may travel slowly or not arrive.',
          textAlign: TextAlign.center,
        ),
      ]);
  Widget avatar(Json f) => CircleAvatar(
        radius: 24,
        backgroundColor: Colors
            .primaries[f['id'].hashCode % Colors.primaries.length].shade100,
        child: Text(
          (f['name'] as String).characters.firstOrNull?.toUpperCase() ?? '?',
          style: const TextStyle(
            color: Color(0xff1b2146),
            fontWeight: FontWeight.w800,
          ),
        ),
      );
  List messages(Json f) =>
      (data['messages'] as List).where((m) => m['friend'] == f['id']).toList();
  bool get offline =>
      net.socket == null &&
      !net.radio.scanning &&
      net.relays.state != RelayState.on;
  String get nearby => offline
      ? 'Looking for a connection'
      : net.peers.isEmpty
          ? 'Looking for neighbours'
          : '${net.peers.length} nearby';
  Widget status() => ListTile(
        onTap: () => go(2),
        leading: Icon(
          Icons.wifi_tethering_rounded,
          color: offline ? Colors.orange : const Color(0xff119976),
        ),
        title: Text(nearby, style: strong),
        subtitle: Text(
          offline
              ? 'Tap to reconnect'
              : "Helping on ${[
                  if (net.radio.scanning) 'Bluetooth',
                  if (net.socket != null) 'Wi-Fi',
                  if (net.relays.state == RelayState.on) 'internet'
                ].join(' & ')}",
        ),
        trailing: const Icon(Icons.chevron_right),
      );
  Widget card(List<Widget> items) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer.withAlpha(150),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: items,
        ),
      );
  Widget choices(String quiet, VoidCallback no, String loud, VoidCallback yes) =>
      Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          TextButton(onPressed: no, child: Text(quiet)),
          FilledButton(onPressed: yes, child: Text(loud)),
        ],
      );
  Widget toggle(String name, String about, bool value,
          ValueChanged<bool>? change) =>
      Material(
        type: MaterialType.transparency,
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(name),
          subtitle: Text(about),
          value: value,
          onChanged: change,
        ),
      );
  String get startAbout => Platform.isAndroid
      ? 'Quietly, after your phone restarts'
      : 'Quietly, when you sign in to this PC';
  bool get updating => updater.step != UpdateStep.ready;
  List<Widget> updateProgress() => [
        if (updating) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: updater.step == UpdateStep.downloading
                ? updater.progress
                : null,
          ),
          const SizedBox(height: 8),
          Text(updater.step == UpdateStep.downloading
              ? 'Downloading… ${(updater.progress * 100).round()}%'
              : Platform.isAndroid
                  ? 'Installing. Android may ask you to confirm.'
                  : 'Installing. HopFerry reopens in a moment.'),
        ],
        if (updater.problem != null) ...[
          const SizedBox(height: 8),
          Text(
            updater.problem!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ];
  Widget updateCard() => card([
        const Text('A new HopFerry is ready', style: strong),
        const SizedBox(height: 6),
        Text('You have $version. Version ${settings.latest} is available.'),
        ...updateProgress(),
        if (!updating) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: choices('Later', settings.later, 'Update now', updater.start),
          ),
        ],
      ]);
  Future<bool> sure(String heading, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(heading),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
                minimumSize: const Size(0, 44),
              ),
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> clearChat(Json f) async {
    if (await sure(
          'Clear this chat?',
          'The messages are deleted from this device only. ${f['name']} keeps their copy, and messages already on their way still arrive.',
          'Clear chat',
        ) &&
        mounted) {
      act('clear', f['id']);
    }
  }

  Future<void> removeFriend(Json f) async {
    if (await sure(
          'Remove ${f['name']}?',
          'Your chat is deleted from this device and messages still waiting to reach ${f['name']} are cancelled. They aren’t told. To talk again, you’ll need a new invitation and to confirm each other again.',
          'Remove',
        ) &&
        mounted) {
      act('remove', f['id']);
      go(tab);
    }
  }

  Widget helpCard() => card([
        const Text('Keep helping when HopFerry is closed?', style: strong),
        const SizedBox(height: 6),
        Text(Platform.isAndroid
            ? 'You can receive messages and carry them for others. Android shows a quiet notification with a Stop button. This uses some battery.'
            : 'You can receive messages and carry them for others. HopFerry stays beside the clock, where you can quit at any time.'),
        toggle('Start automatically', startAbout, startToo,
            (on) => setState(() => startToo = on)),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: choices(
            'Not now',
            () => settings.help(background: false),
            'Keep helping',
            () => settings.help(background: true, autostart: startToo),
          ),
        ),
      ]);
  String get dataPromise => Platform.isAndroid
      ? 'Never uses this phone’s mobile data.'
      : 'Wi-Fi or cable only. Windows can mistake a phone hotspot for Wi-Fi.';
  Widget internetCard() => card([
        const Text('Reach friends further away', style: strong),
        const SizedBox(height: 6),
        const Text(
            'Recommended. With Wi-Fi internet, HopFerry can also pass sealed messages through public relays. A message can then go online as soon as anyone carrying it reaches Wi-Fi.'),
        const SizedBox(height: 10),
        Text(dataPromise, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        const Text(
            'Relays are run by other people. They can’t read messages. They can see your internet address and when you connect.'),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: choices('Not now', () => settings.allowInternet(false),
              'Turn on', () => settings.allowInternet(true)),
        ),
      ]);
  String get internetStatus => switch (net.relays.state) {
        RelayState.off => 'Off',
        RelayState.waiting => Platform.isAndroid
            ? 'Waiting for Wi-Fi'
            : 'Waiting for Wi-Fi or a cable',
        RelayState.hotspot => 'Paused. This looks like a phone hotspot',
        RelayState.limit => 'Daily limit reached. Continues tomorrow',
        RelayState.connecting => 'Connecting…',
        RelayState.blocked => 'This network blocks relays',
        RelayState.on =>
          'Internet helping • ${(net.relays.bytes / 1e6).toStringAsFixed(1)} MB today',
      };
  Widget directory() => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          Row(
            children: [
              Expanded(child: title(destinations[tab])),
              IconButton.filled(
                tooltip: 'Add a friend',
                onPressed: add,
                icon: const Icon(Icons.person_add_alt_1_rounded),
              ),
            ],
          ),
          gap,
          if (settings.showUpdate)
            updateCard()
          else if (!settings.asked)
            helpCard()
          else if (!settings.internetAsked)
            internetCard(),
          status(),
          gap,
          if (friends.isEmpty) ...[
            const Harbour(),
            gap,
            const Text(
              'Who’s coming aboard?',
              style: strong,
              textAlign: TextAlign.center,
            ),
            gap,
            const Text(
              'Share an invitation to start your first private chat.',
              textAlign: TextAlign.center,
            ),
            gap,
            button('Add a friend', Icons.add_rounded, add),
          ],
          for (final f in friends)
            ListTile(
              leading: avatar(f),
              selected: f['id'] == selected,
              title: Text(f['name'], style: strong),
              subtitle: Text(
                !(f['me'] && f['them'])
                    ? 'Confirm friendship'
                    : tab == 1
                        ? 'Connected'
                        : messages(f).lastOrNull?['text'] ?? 'Say hello 👋',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => setState(() {
                if (selected != f['id']) {
                  draft.clear();
                }
                selected = f['id'];
                adding = false;
              }),
            ),
        ],
      );
  Future<void> scan() async {
    bool done = false;
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: const Text('Scan invitation')),
          body: MobileScanner(
            onDetect: (capture) {
              final raw = capture.barcodes.firstOrNull?.rawValue;
              if (!done && raw != null) {
                done = true;
                Navigator.pop(ctx, raw);
              }
            },
          ),
        ),
      ),
    );
    if (mounted && result != null) {
      code.text = result;
      act('pair', result);
    }
  }

  Widget invitation() {
    final secret = data['code'];
    if (data['paired'] != before && friends.isNotEmpty) {
      return chat(friends.last);
    }
    return panel([
      title('Add a friend'),
      gap,
      if (secret == null) ...[
        const Text(
          'One of you creates an invitation. The other scans it or types the code.',
        ),
        gap,
        button('Create an invitation', Icons.qr_code, () => act('pair')),
        gap,
        const Divider(),
        gap,
        if (Platform.isAndroid)
          OutlinedButton.icon(
            onPressed: scan,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan an invitation'),
          ),
        gap,
        TextField(
          controller: code,
          maxLines: 3,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Invitation code'),
        ),
        gap,
        button('Use code', Icons.arrow_forward, () {
          final s = code.text.replaceAll(RegExp(r'[\s-]'), '');
          if (s.isNotEmpty) {
            act('pair', s);
          }
        }),
      ] else ...[
        const Text('Waiting for your friend…', style: strong),
        gap,
        const Text(
          'Keep both apps open. Share this code privately with one person only. It expires in an hour.',
        ),
        gap,
        Text(
          settings.internet
              ? 'Your friend can be anywhere if you both use HopFerry with Wi-Fi internet.'
              : 'Stay near each other, or turn on Wi-Fi internet in Settings to pair from anywhere.',
        ),
        gap,
        Center(
          child: QrImageView(
            data: secret,
            size: 218,
            backgroundColor: Colors.white,
          ),
        ),
        gap,
        SelectableText(
          secret,
          textAlign: TextAlign.center,
          style: const TextStyle(fontFamily: 'monospace'),
        ),
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: secret));
            toast('Invitation copied');
          },
          icon: const Icon(Icons.copy),
          label: const Text('Copy code'),
        ),
        TextButton(
          onPressed: () => act('cancel'),
          child: const Text('Cancel invitation'),
        ),
      ],
    ]);
  }

  Widget chat(Json f) {
    final id = f['id'];
    if (!(f['me'] && f['them'])) {
      return panel([
        avatar(f),
        gap,
        title(f['name']),
        gap,
        const Text(
          'Check that this ID matches the one in your friend’s Settings.',
        ),
        gap,
        SelectableText(id),
        gap,
        if (!f['me']) ...[
          button('Confirm friend', Icons.check, () => act('confirm', id)),
          TextButton(
            onPressed: () {
              act('remove', id);
              go(tab);
            },
            child: const Text('The IDs don’t match. Remove'),
          ),
        ] else ...[
          const Text('Waiting for your friend to confirm…'),
          gap,
          const Text(
              'Nothing after a few days? Pair again with a new invitation.'),
          gap,
          TextButton(
            onPressed: () => removeFriend(f),
            child: const Text('Remove friend'),
          ),
        ],
      ]);
    }
    final thread = messages(f).reversed.toList();
    return Column(
      children: [
        ListTile(
          leading: avatar(f),
          title: Text(f['name'], style: strong),
          subtitle: const Text('Private conversation'),
          trailing: PopupMenuButton<String>(
            tooltip: 'Chat options',
            onSelected: (choice) =>
                choice == 'clear' ? clearChat(f) : removeFriend(f),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'clear', child: Text('Clear chat')),
              PopupMenuItem(value: 'remove', child: Text('Remove friend')),
            ],
          ),
        ),
        Expanded(
          child: thread.isEmpty
              ? const Center(child: Text('Send a hello 👋', style: strong))
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  itemCount: thread.length,
                  itemBuilder: (context, i) {
                    final m = thread[i];
                    final bool mine = m['mine'];
                    final time = DateTime.fromMillisecondsSinceEpoch(
                      m['time'] * 1000,
                    );
                    return Align(
                      alignment:
                          mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * .69,
                        ),
                        padding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 16,
                        ),
                        decoration: BoxDecoration(
                          color: mine
                              ? ocean
                              : Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              m['text'],
                              style: TextStyle(
                                fontSize: 16,
                                color: mine ? Colors.white : null,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                TimeOfDay.fromDateTime(time).format(context),
                                if (mine)
                                  m['delivered'] == true
                                      ? 'Delivered'
                                      : DateTime.now()
                                                  .difference(time)
                                                  .inDays >=
                                              7
                                          ? 'Unconfirmed'
                                          : 'Awaiting delivery',
                              ].join(' · '),
                              style: TextStyle(
                                fontSize: 11,
                                color: mine ? Colors.white70 : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: draft,
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(hintText: 'Message'),
                ),
              ),
              IconButton.filled(
                tooltip: 'Send',
                onPressed: () {
                  if (draft.text.trim().isNotEmpty) {
                    act('send', id, draft.text.trim());
                  }
                },
                icon: const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget info() => tab == 2
      ? panel([
          title('Nearby'),
          gap,
          const Harbour(),
          gap,
          status(),
          if (net.socket == null || !net.radio.scanning)
            button('Try again', Icons.refresh, net.connect),
          gap,
          const Text('Every phone and computer helps', style: strong),
          gap,
          const Text(
            'When two devices meet, they pass messages along automatically. A passing car can take a message down the road, then hand it to another phone or computer. Both need HopFerry running and enough time to connect.',
          ),
          gap,
          Text(net.radio.advertising
              ? 'Bluetooth • Looking and visible'
              : net.radio.scanning
                  ? 'Bluetooth • Looking only'
                  : 'Bluetooth • Unavailable'),
          gap,
          Text('Internet • $internetStatus'),
          gap,
          Text('Items waiting to travel: ${data["pending"]}'),
          const Text('Includes invitations and delivery confirmations.'),
        ])
      : panel([
          title('Settings'),
          gap,
          Text(data['name'], style: strong),
          gap,
          const Text('My HopFerry ID'),
          SelectableText(data['id']),
          gap,
          const Divider(),
          gap,
          const Text('Helping others', style: strong),
          gap,
          const Text(
            'Always on while HopFerry is running. Messages travel over Bluetooth, local Wi-Fi and, if you allow it, the internet. They expire after seven days.',
          ),
          toggle(
            'Keep helping when closed',
            Platform.isAndroid
                ? 'Shows a quiet notification and uses some battery'
                : 'Stays beside the clock until you quit',
            settings.background,
            (on) => settings.help(background: on),
          ),
          toggle(
            'Start automatically',
            startAbout,
            settings.autostart,
            settings.background
                ? (on) => settings.help(background: true, autostart: on)
                : null,
          ),
          if (settings.background && !settings.ready)
            Text(
              Platform.isAndroid
                  ? 'Allow Nearby devices for HopFerry in Android Settings to keep helping.'
                  : 'Windows has turned this off. Switch HopFerry on in Task Manager, under Startup apps.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          gap,
          const Divider(),
          gap,
          const Text('Wi-Fi internet', style: strong),
          toggle(
            'Reach friends further away',
            'Passes sealed messages through public relays. $dataPromise',
            settings.internet,
            settings.allowInternet,
          ),
          if (settings.internet) ...[
            Text(internetStatus,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
          ],
          Text(
            Platform.isAndroid
                ? 'Relays can’t read messages, but can see your internet address and when you connect. Uses up to 25 MB a day.'
                : 'Relays can’t read messages, but can see your internet address and when you connect. Uses up to 25 MB a day. If you use a phone hotspot, mark it as metered in Windows Settings to keep HopFerry off it.',
          ),
          gap,
          const Divider(),
          gap,
          const Text('Updates', style: strong),
          toggle(
            'Tell me about new versions',
            'Checks our website about once a day when there is internet. Your name, ID and messages are never sent. Updates install only when you choose, and only if HopFerry signed them.',
            settings.updates,
            settings.allowUpdates,
          ),
          if (settings.updateReady) ...[
            gap,
            if (!updating)
              button('Update to HopFerry ${settings.latest}',
                  Icons.download_rounded, updater.start),
            ...updateProgress(),
          ],
          gap,
          const Text('HopFerry $version • Early preview'),
        ]);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([net, settings, updater]),
        builder: (context, _) {
          final wide = MediaQuery.sizeOf(context).width >= 850;
          final onboard = data['name'] == '';
          final chosen =
              friends.where((f) => f['id'] == selected).firstOrNull;
          final detail = adding || chosen != null;
          final page = adding
              ? invitation()
              : chosen != null
                  ? chat(chosen)
                  : null;
          return PopScope(
            canPop: !detail,
            onPopInvokedWithResult: (pop, _) {
              if (!pop) {
                go(tab);
              }
            },
            child: Scaffold(
              bottomNavigationBar: wide || onboard || detail
                  ? null
                  : NavigationBar(
                      selectedIndex: tab,
                      onDestinationSelected: go,
                      destinations: [
                        for (int i = 0; i < 4; i++)
                          NavigationDestination(
                            icon: Icon(icons[i]),
                            label: destinations[i],
                          ),
                      ],
                    ),
              body: SafeArea(
                child: Column(
                  children: [
                    if (net.fault != null) Text(net.fault!),
                    Expanded(
                      child: onboard
                          ? welcome()
                          : Row(
                              children: [
                                if (wide) ...[
                                  NavigationRail(
                                    selectedIndex: tab,
                                    onDestinationSelected: go,
                                    labelType: NavigationRailLabelType.all,
                                    leading: const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 20),
                                      child: Icon(
                                        Icons.directions_boat_rounded,
                                        color: ocean,
                                        size: 36,
                                      ),
                                    ),
                                    destinations: [
                                      for (int i = 0; i < 4; i++)
                                        NavigationRailDestination(
                                          icon: Icon(icons[i]),
                                          label: Text(destinations[i]),
                                        ),
                                    ],
                                  ),
                                  const VerticalDivider(width: 1),
                                ],
                                if (wide && tab < 2) ...[
                                  SizedBox(width: 345, child: directory()),
                                  const VerticalDivider(width: 1),
                                ],
                                Expanded(
                                  child: detail
                                      ? Column(
                                          children: [
                                            Align(
                                              alignment: Alignment.centerLeft,
                                              child: BackButton(
                                                onPressed: () => go(tab),
                                              ),
                                            ),
                                            Expanded(child: page!),
                                          ],
                                        )
                                      : tab >= 2
                                          ? info()
                                          : wide
                                              ? panel([
                                                  brand(),
                                                  gap,
                                                  const Harbour(),
                                                  gap,
                                                  const Text(
                                                    'Choose a conversation or add a friend.',
                                                    textAlign: TextAlign.center,
                                                  ),
                                                ])
                                              : directory(),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}
