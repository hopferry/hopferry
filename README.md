<div align="center">
  <img src="https://hopferry.github.io/hopferry/avatar.png" width="88" alt="White ferry with an orange flag">
  <h1>HopFerry</h1>
  <p><strong>Out of signal. Still in touch.</strong></p>
  <p>Offline, end-to-end encrypted text messaging for Android and Windows.</p>
  <p>
    <a href="https://hopferry.github.io/hopferry/">Website</a> &nbsp; · &nbsp;
    <a href="https://github.com/hopferry/hopferry/releases">Downloads</a> &nbsp; · &nbsp;
    <a href="https://hopferry.github.io/hopferry/#journey">Try the interactive journey</a> &nbsp; · &nbsp;
    <a href="CONTRIBUTING.md">Contribute</a>
  </p>
  <a href="https://github.com/hopferry/hopferry/actions/workflows/check.yml"><img alt="Android and Windows build status" src="https://github.com/hopferry/hopferry/actions/workflows/check.yml/badge.svg?branch=main"></a>
  <a href="LICENSE"><img alt="Apache 2.0" src="https://img.shields.io/badge/license-Apache_2.0-3146e7"></a>
  <p></p>
  <img src="https://hopferry.github.io/hopferry/fjord.webp" width="100%" alt="A ferry crosses the inlet between two villages at sunset">
</div>

## One message, many small journeys

Imagine you’re at the lake and your friend is back in town. Your phone has no internet. A passenger’s phone picks up your encrypted message, carries it down the road and passes it to a nearby computer. Later, your friend walks past and receives it.

Every connected HopFerry device helps automatically over **Bluetooth or local Wi-Fi**. There’s no central server, phone number or account to set up. The people carrying the message don’t need to be your contacts.

> [!IMPORTANT]
> **Early preview for testing.** Use non-sensitive messages. The protocol has not had an independent security review. Delivery depends on real encounters and can fail. Never rely on HopFerry for emergencies.

## Get aboard

| Device | [Get the preview](https://github.com/hopferry/hopferry/releases) | Open it |
| --- | --- | --- |
| Android 12+ · ARM64 | `HopFerry-Android-arm64.apk` | Open the APK on your phone. |
| Windows 11 · x64 | `HopFerry-Windows-x64.zip` | Extract the entire folder, then open `hopferry.exe`. |

Check each download against the SHA-256 file on its release page. The Windows app is unsigned and Windows may display a SmartScreen warning.

<img align="right" src="https://raw.githubusercontent.com/hopferry/hopferry/main/preview.png" width="192" alt="Welcome screen showing a little ferry on the water">

### Meet your first friend

1. **Join on two devices.** Choose a name, allow nearby device access and keep the app open. Everyone helps carry private messages.
2. **Invite someone.** Choose **Add a friend**. One person creates a single-use invitation and shares it privately. The other scans it on Android or enters the code. Invitations expire in one hour.
3. **Check both IDs.** Compare the ID shown for your friend with the one in their Settings. Both people confirm before sending.
4. **Say hello.** A delivery confirmation has to travel back to you. No receipt yet? Your message might already have arrived.

### Try the three-device test

Move the two friends onto different networks and out of Bluetooth range. Bring a third device running HopFerry near the sender, then near the recipient. Take it back again to carry the receipt. The helper should never see a chat appear.

<br clear="right">

## Under the hood

| Component | Role |
| --- | --- |
| [Flutter app](app/lib) | Chats, invitations, local Wi-Fi discovery and short Bluetooth exchanges |
| [Rust core](core/src/lib.rs) | Device identities, pairing, encrypted storage, forwarding and delivery confirmations |
| [Protocol notes](PROTOCOL.md) | Queue limits, expiry, privacy trade-offs and device tests |
| [GitHub Actions](.github/workflows/check.yml) | Automated checks and Android and Windows builds |

## Help improve HopFerry

Real-world reports are especially useful. Tell us which two devices met, how long they stayed nearby and whether a receipt came back. Please leave out personal messages, codes and locations.

[Contributor guide](CONTRIBUTING.md) · [Report a bug](https://github.com/hopferry/hopferry/issues/new/choose) · [Report a security issue privately](https://github.com/hopferry/hopferry/security/advisories/new)

## License

HopFerry’s original code is available under the [Apache License 2.0](LICENSE). Plus Jakarta Sans is distributed under its [SIL Open Font License](app/fonts/OFL.txt). See [third-party notices](THIRD_PARTY.md).
