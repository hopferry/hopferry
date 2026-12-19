<img src="docs/avatar.png" width="94" alt="HopFerry logo">

# HopFerry

**Private messages that travel without internet.** HopFerry is an experimental messenger for Android and Windows. Each participant automatically carries encrypted messages for others. Two friends can exchange texts even if they never share a network at the same time.

[Website](https://hopferry.github.io/hopferry/) · [Downloads](https://github.com/hopferry/hopferry/releases) · [Welcome screen](preview.png)

Use test messages only. Delivery depends on encounters, and the protocol has not had an independent security review.


## Try it

1. Start the app on two test devices. Enter a name and tap **Join & help carry messages**. Every connected installation automatically carries messages, including devices passing on the road. Allow nearby device permissions. Keep the app open for testing.
2. On one device, choose **Add a friend** and create an invitation. Scan it on Android or enter the code on either platform. Treat the code as private. The invitation expires after one hour. Leave both apps open until the handshake finishes. Compare your friend's ID with their Settings screen and confirm on both devices.
3. Send a short text. Delivered means the sender received an encrypted acknowledgement. The sender cannot tell when an offline recipient first saw the message.
4. To test carrying, move the two friends beyond Bluetooth range and onto separate networks. Take a third device running HopFerry to one friend and then the other. Bring it back for the receipt. For a longer chain, use a second phone and a stationary computer as intermediaries. No travel setting, GPS tracking or car pairing is involved.

Use a private test network. Local UDP broadcasts use port 42751. Firewalls, client isolation, network permissions or radio settings can prevent discovery. The Nearby count is an estimate from recent radio contacts and may count both interfaces of a device.

## Build and test

Use Flutter 3.50.3, Rust stable and the platform dependencies reported by flutter doctor. Run commands from the repository root. The GitHub Actions workflow in .github/workflows/check.yml also defines preview builds. Main-branch Android packages use a dedicated signing key from Actions secrets. Windows builds are unsigned.

Linux development checks use the Rust shared library in the Flutter test process.

```sh
(cd core && cargo test --locked && cargo build --locked)
cd app
flutter pub get
flutter analyze
LD_LIBRARY_PATH="$PWD/../core/target/debug" flutter test
```

Windows x64 requires the MSVC Rust toolchain and Visual Studio Desktop development with C++. CMake installs the DLL in the application directory. Keep the whole Release folder together.

```powershell
cd core
cargo build --locked --release
cd ../app
flutter build windows
```

Android ARM64 requires JDK 17, Android SDK and NDK. Set ANDROID_NDK_HOME to the installed NDK directory. The following builds a debug APK for testing only.

```sh
rustup target add aarch64-linux-android
cargo install cargo-ndk --locked
cd core
cargo ndk -t arm64-v8a -p 31 -o ../app/android/app/src/main/jniLibs build --release --locked
cd ../app
flutter build apk --debug --target-platform android-arm64
```

## What the prototype does

- A device's ID fingerprints its static X25519 public key. Invitations wrap a Noise XXpsk3 exchange with a random 256-bit secret. Each endpoint supplies a random directional key inside the handshake. Both confirmations are required to send text. A pending handshake lives in memory. Restarting midway can require a new invitation.
- XChaCha20-Poly1305 protects text, receipts and the on-disk snapshot. Flutter secure storage holds the local vault key. There is no account recovery. Text is limited to 600 UTF-8 bytes. The relay accepts up to 512 queued items including local items before declining new third-party packets. Message envelopes expire after seven days. Chat history remains local.
- BLE scans automatically and advertises where supported. A fresh encounter exchanges up to eight packets per batch, starting with recent arrivals then rotating through older packets. Incomplete frames are discarded and the original stays queued. Local Wi-Fi uses periodic broadcasts and a rate-limited burst on discovery. Neither transport requires a server. Android attempts a connected-device foreground service while the task exists. Windows requires the app to stay running.
- This version uses bounded flooding. There is no network-wide copy budget, inventory sync or guaranteed delivery. Unknown devices can fill relay queues. Packet sizes, expiry times, radio identifiers and repeated traffic are observable. No security audit or key ratchet has been completed. Use test messages only.

## Hardware checks still needed

Verify Android to Android, Android to Windows and Windows to Windows on a LAN without internet and then Bluetooth alone. Check discovery when only one adapter can advertise, permission denial, app restart, screen lock, battery use and transfer time. With a passenger operating a test device, measure successful transfers at different distances and speeds. Short encounters may end before discovery or transfer finishes. Never interact with the app while driving.
