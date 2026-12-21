# How HopFerry carries a message

- A device's ID fingerprints its static X25519 public key. Invitations wrap a Noise XXpsk3 exchange with a random 256-bit secret. Each endpoint supplies a random directional key inside the handshake. Both confirmations are required to send text. A pending handshake lives in memory. Restarting midway can require a new invitation. Pairing again with the same person replaces the old keys, and both people confirm again. A received text also counts as its sender's confirmation, in case that one was lost.
- XChaCha20-Poly1305 protects text, receipts and the on-disk snapshot. Flutter secure storage holds the local vault key. There is no account recovery. Text is limited to 600 UTF-8 bytes. The relay accepts up to 512 queued items including local items before declining new third-party packets. Message envelopes expire after seven days. Clocks may disagree by up to a day. Chat history remains local.
- BLE scans automatically and advertises where supported. A fresh encounter exchanges up to eight packets per batch, starting with recent arrivals then rotating through older packets. Incomplete frames are discarded and the original stays queued. Local Wi-Fi uses periodic broadcasts and a rate-limited burst on discovery. Neither of these transports requires a server. Android runs a connected-device foreground service while HopFerry is open. With the person's permission it continues after the app is closed and can start after a reboot, following the first unlock. Windows can continue behind a notification area icon and start at sign-in. Background Android scans run less often to save battery. Some phones still stop background apps, and Wi-Fi may pause during sleep.
- Nearby forwarding uses bounded flooding. There is no network-wide copy budget, inventory sync or guaranteed delivery. Unknown devices can fill relay queues, and can pass on a packet with a false label so that later carriers can't put it online. Packet sizes, expiry times, radio identifiers and repeated traffic are observable. No security audit or key ratchet has been completed. Use test messages only.

## Public relays

This is off until the person turns it on. HopFerry then leaves sealed packets on public [Nostr](https://github.com/nostr-protocol/nostr) relays, and collects its own from them.

- **Labels.** Each packet has a 128-bit label: a truncated SHA-256 of the direction's message key and the day number. Only the two friends can compute it. Invitations use a label made from the invitation secret. Carriers see labels but cannot link them to a person or to another day. Versions before 0.3.0 drop the label, so a copy they pass on cannot go online unless a labelled copy arrives too.
- **Events.** A packet becomes an event of kind 4275 with the tags `t` (label), `x` (packet ID) and `expiration`. Every event is signed with a new random key. Carriers first ask whether the packet is already there.
- **Collecting.** A device asks for its labels from the last eight days. It only accepts packets it can decrypt, so strangers cannot fill its queue through a relay.
- **What relays see.** IP addresses, connection times, packet sizes and which labels one connection asks for. The number of labels suggests how many friends someone has. Relays cannot read text or names. They can delay, drop or keep copies of packets past their expiry.
- **Which network.** Android requires validated, unmetered Wi-Fi or Ethernet and binds connections to it. Windows requires a connection it classes as unrestricted and that is not mobile broadband. If Windows can't tell, only a cable is used. Address ranges used by iPhone hotspots and many Android hotspots are refused. A phone hotspot outside those ranges can still look like ordinary Wi-Fi to Windows.
- **Limits.** Up to five relays at once and about 25 MB a day. Compression is off and a relay that sends over 1 MB without finishing a message is disconnected, so it can't exhaust memory. The relay list is in [relays.dart](app/lib/relays.dart).
- **How relays were chosen.** On 20 December 2026 we took relays in common use, left out paid, sign-in and single-purpose ones, and tested 27. The 14 in the list accepted a random packet, returned it and answered all 24 checks over about 30 minutes. One of them, `relay.nostr.com`, publishes how long it keeps events: 30 days. The others don't say.

Relays are run by volunteers and companies with no connection to HopFerry. None of them promises to store or deliver anything.

## The update check

HopFerry fetches `https://hopferry.github.io/hopferry/version.json` at launch and about once a day to see if a newer version exists. The request carries no name, ID or message data. GitHub, which hosts the file, can see the IP address. **Settings → Tell me about new versions** turns it off.

Since 0.4.0 the file also describes each download: its address on the GitHub release, its size and its SHA-256. That description is signed with a BIP340 Schnorr key held only by the [release workflow](.github/workflows/stage.yml), and the public key is compiled into the Rust core. Nothing downloads until the person taps **Update now**. The core then checks the signature, that the release names this version and that the file has exactly the size and hash it describes. Only then does HopFerry hand it on:

- **Android** passes the APK to the system installer, which also requires the project's signing key. Android asks the person to confirm, and may stop asking once HopFerry installed itself.
- **Windows, installed** asks Velopack's `Update.exe` to swap in the new package once HopFerry has closed, then reopen it.
- **Windows, from the ZIP** runs the new installer, which moves it to an installed copy. Chats stay where they are, in the user's application data.

If the notice can't be checked, as with files from before 0.4.0, HopFerry opens the download page instead. A stolen signing key would let someone offer a malicious Windows update. On Android it would also need the APK signing key.

## Hardware checks still needed

Verify Android to Android, Android to Windows and Windows to Windows on a LAN without internet and then Bluetooth alone. Check discovery when only one adapter can advertise, permission denial, app restart, reboot with automatic start, hours in the background, screen lock, battery use and transfer time. With a passenger operating a test device, measure successful transfers at different distances and speeds. Short encounters may end before discovery or transfer finishes. Never interact with the app while driving.
