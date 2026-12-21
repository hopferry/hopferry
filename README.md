<div align="center">
  <img src="https://hopferry.github.io/hopferry/avatar.png" width="88" alt="White ferry with an orange flag">
  <h1>HopFerry</h1>
  <p><strong>Out of signal. Still in touch.</strong></p>
  <p>Offline-first, end-to-end encrypted text messaging for Android and Windows.</p>
  <p>
    <a href="https://hopferry.github.io/hopferry/">Website</a> &nbsp; · &nbsp;
    <a href="https://github.com/hopferry/hopferry/releases">Downloads</a> &nbsp; · &nbsp;
    <a href="https://hopferry.github.io/hopferry/#journey">Try the interactive journey</a> &nbsp; · &nbsp;
    <a href="#roadmap">Roadmap</a> &nbsp; · &nbsp; <a href="CONTRIBUTING.md">Contribute</a>
  </p>
  <a href="https://github.com/hopferry/hopferry/actions/workflows/check.yml"><img alt="Android and Windows build status" src="https://github.com/hopferry/hopferry/actions/workflows/check.yml/badge.svg?branch=main"></a>
  <a href="LICENSE"><img alt="Apache 2.0" src="https://img.shields.io/badge/license-Apache_2.0-3146e7"></a>
  <p></p>
  <img src="https://hopferry.github.io/hopferry/fjord.webp" width="100%" alt="A ferry crosses the inlet between two villages at sunset">
</div>

> [!WARNING]
> **Few people use HopFerry yet.** Messages may not travel far, may take days, and **may never arrive**. You may also miss messages sent to you. It works best when you and your friends run it and meet often.

## One message, many small journeys

Imagine you’re at the lake and your friend is back in town. Your phone has no internet. A passenger’s phone picks up your encrypted message, carries it down the road and passes it to a nearby computer. Later, your friend walks past and receives it.

Every connected HopFerry device helps automatically over **Bluetooth or local Wi-Fi**. If you allow it, sealed messages can also cross the internet through [public relays](PROTOCOL.md#public-relays) when a device has Wi-Fi. There’s no HopFerry server, phone number or account to set up. The people carrying the message don’t need to be your contacts.

> [!IMPORTANT]
> **Early preview for testing.** Use non-sensitive messages. The protocol has not had an independent security review. Delivery depends on real encounters and can fail. Never rely on HopFerry for emergencies.

## Get aboard

| Device | [Get the preview](https://github.com/hopferry/hopferry/releases) | Open it |
| --- | --- | --- |
| Android 12+ · ARM64 | [**HopFerry-Android-arm64.apk**](https://github.com/hopferry/hopferry/releases/download/v0.4.0-preview.1/HopFerry-Android-arm64.apk) | Open the APK on your phone. |
| Windows 11 · x64 | [**HopFerry-Windows-x64-Setup.exe**](https://github.com/hopferry/hopferry/releases/download/v0.4.0-preview.1/HopFerry-Windows-x64-Setup.exe) | Run it. HopFerry appears in the Start menu and on the desktop. |

Check each download against the [SHA-256 file](https://github.com/hopferry/hopferry/releases/download/v0.4.0-preview.1/SHA256SUMS.txt). The Windows app is unsigned and Windows may display a SmartScreen warning. Prefer not to install on Windows? Extract the [portable ZIP](https://github.com/hopferry/hopferry/releases/download/v0.4.0-preview.1/HopFerry-Windows-x64.zip) and open `hopferry.exe`. From 0.4.0, **Update now** installs new versions from inside the app.

<img align="right" src="https://raw.githubusercontent.com/hopferry/hopferry/main/preview.png" width="192" alt="Welcome screen showing a little ferry on the water">

### Meet your first friend

1. **Join on two devices.** Choose a name, allow nearby device access and decide whether HopFerry keeps helping after you close it. Everyone helps carry private messages while it runs.
2. **Invite someone.** Choose **Add a friend**. One person creates a single-use invitation and shares it privately. The other scans it on Android or enters the code. You can be anywhere if you both turn on Wi-Fi internet. Invitations expire in one hour.
3. **Check both IDs.** Compare the ID shown for your friend with the one in their Settings. Both people confirm before sending.
4. **Say hello.** A delivery confirmation has to travel back to you. No receipt yet? Your message might already have arrived.

### Try the three-device test

Turn off **Reach friends further away** in Settings on all three. Move the two friends onto different networks and out of Bluetooth range. Bring a third device running HopFerry near the sender, then near the recipient. Take it back again to carry the receipt. The helper should never see a chat appear.

<br clear="right">

## Under the hood

| Component | Role |
| --- | --- |
| [Flutter app](app/lib) | Chats, invitations, local Wi-Fi discovery, short Bluetooth exchanges and public relays |
| [Rust core](core/src/lib.rs) | Device identities, pairing, encrypted storage, forwarding and delivery confirmations |
| [Protocol notes](PROTOCOL.md) | Queue limits, expiry, privacy trade-offs and device tests |
| [GitHub Actions](.github/workflows/check.yml) | Automated checks and Android and Windows builds |

## Help improve HopFerry

Real-world reports are especially useful. Tell us which two devices met, how long they stayed nearby and whether a receipt came back. Please leave out personal messages, codes and locations.

[Contributor guide](CONTRIBUTING.md) · [Report a bug](https://github.com/hopferry/hopferry/issues/new/choose) · [Report a security issue privately](https://github.com/hopferry/hopferry/security/advisories/new)

## License

HopFerry’s original code is available under the [Apache License 2.0](LICENSE). Plus Jakarta Sans is distributed under its [SIL Open Font License](app/fonts/OFL.txt). The Windows installer is made with Velopack under the [MIT license](app/windows/VELOPACK-LICENSE.txt). See [third-party notices](THIRD_PARTY.md).

## Roadmap

### Working in the preview

- [x] [First public preview](https://github.com/hopferry/hopferry/releases/tag/v0.1.0-preview.1) with a signed Android APK and a Windows ZIP tested for launch
- [x] Android and Windows clients with one-time invitations and mutual confirmation
- [x] Encrypted text, local history and delivery confirmations
- [x] Automatic forwarding over nearby Bluetooth and local Wi-Fi connections
- [x] Simulated house → car → house → car handoff and interrupted-transfer tests

### New in 0.4.0

- [x] Remove a friend or clear a chat
- [x] Update with one tap: downloads are checked against a release signature before installing
- [x] A Windows installer with Start menu and desktop shortcuts and no admin rights needed

### New in 0.3.1

- [x] Security review by the project, with fixes for malformed messages, hostile relays and scanner statistics
- [x] An interrupted pairing can be repaired with a new invitation
- [x] Messages that arrive before their confirmation are kept, and undeliverable text is refused when sending

### New in 0.3.0

- [x] Optional Wi-Fi internet through public relays, so a message can go online once a carrier reaches Wi-Fi
- [x] Pairing from anywhere when both friends turn it on
- [x] Mobile data and metered connections left alone, with a daily limit

### New in 0.2.0

- [x] Optional background helping: a quiet notification on Android, an icon beside the clock on Windows
- [x] Optional automatic start after a phone restart or Windows sign-in
- [x] New message notifications that never show the sender or text
- [x] A notice when a new version is available, with a switch to turn it off

### Next up · reliability first

- [ ] Measure real handoff times on Android and Windows, including locked screens and short encounters.
- [ ] Compare battery use during a day of walking, stationary use and travel.
- [ ] Prioritise unseen messages during short encounters and reduce redundant copies.
- [ ] Stop strangers from filling the space set aside for carrying messages.
- [ ] Improve status messages when the radios are off or a delivery expires.
- [ ] Arrange an independent protocol review and evaluate forward secrecy before recommending sensitive use.
- [ ] Sign Windows releases with a trusted publisher identity.

### Further out · ideas to explore

- [ ] Small group conversations and optional voice notes with strict size limits.
- [ ] Wi-Fi Direct and support for dedicated long-range radios.
- [ ] Low-power stationary helpers for community spaces.

Priorities may change as we test on real devices. [Share an idea or a field report](https://github.com/hopferry/hopferry/issues).
