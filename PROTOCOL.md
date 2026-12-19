# How HopFerry carries a message

- A device's ID fingerprints its static X25519 public key. Invitations wrap a Noise XXpsk3 exchange with a random 256-bit secret. Each endpoint supplies a random directional key inside the handshake. Both confirmations are required to send text. A pending handshake lives in memory. Restarting midway can require a new invitation.
- XChaCha20-Poly1305 protects text, receipts and the on-disk snapshot. Flutter secure storage holds the local vault key. There is no account recovery. Text is limited to 600 UTF-8 bytes. The relay accepts up to 512 queued items including local items before declining new third-party packets. Message envelopes expire after seven days. Chat history remains local.
- BLE scans automatically and advertises where supported. A fresh encounter exchanges up to eight packets per batch, starting with recent arrivals then rotating through older packets. Incomplete frames are discarded and the original stays queued. Local Wi-Fi uses periodic broadcasts and a rate-limited burst on discovery. Neither transport requires a server. Android runs a connected-device foreground service while HopFerry is open. With the person's permission it continues after the app is closed and can start after a reboot, following the first unlock. Windows can continue behind a notification area icon and start at sign-in. Background Android scans run less often to save battery. Some phones still stop background apps, and Wi-Fi may pause during sleep.
- This version uses bounded flooding. There is no network-wide copy budget, inventory sync or guaranteed delivery. Unknown devices can fill relay queues. Packet sizes, expiry times, radio identifiers and repeated traffic are observable. No security audit or key ratchet has been completed. Use test messages only.

## The one internet request

HopFerry fetches `https://hopferry.github.io/hopferry/version.json` at launch and about once a day to see if a newer version exists. The request carries no name, ID or message data. GitHub, which hosts the file, can see the IP address. **Settings → Tell me about new versions** turns it off. HopFerry opens the download page and never installs anything itself.

## Hardware checks still needed

Verify Android to Android, Android to Windows and Windows to Windows on a LAN without internet and then Bluetooth alone. Check discovery when only one adapter can advertise, permission denial, app restart, reboot with automatic start, hours in the background, screen lock, battery use and transfer time. With a passenger operating a test device, measure successful transfers at different distances and speeds. Short encounters may end before discovery or transfer finishes. Never interact with the app while driving.
