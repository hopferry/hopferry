# Contributing to HopFerry

You can help by reporting a difficult handoff, improving a screen or testing a small change. Please be kind, use test identities and respect the privacy of everyone nearby.

## A useful field report

- Mention the app version, operating systems, device models and the transport you tested.
- Describe the order of encounters. Include whether screens were locked and how long devices were together.
- Tell us whether the recipient saw duplicates or the sender received a confirmation.
- Never attach real invitations, IDs, chat contents, precise locations or unedited logs. Test moving devices only as a passenger.

Use the [issue form](https://github.com/hopferry/hopferry/issues/new/choose) for ordinary bugs. Follow [SECURITY.md](SECURITY.md) for vulnerabilities.

## Proposing a change

Fork the repository and branch from main. Keep the change focused and explain the behaviour someone will notice. Discuss changes to pairing, encryption or the wire format before implementing them. Include compatibility and privacy implications, plus a regression test where possible.

Open a pull request with the testing you completed and any gaps. Screenshots should show invented data only. Do not commit signing material, device state, private keys or build outputs. By submitting original work you agree to license it under the project's Apache 2.0 terms.

## Run the checks

Use Flutter 3.50.3 and stable Rust. Run commands from the repository root. The test process loads the Rust library through FFI. These commands match the Ubuntu test runner.

```sh
(cd core && cargo fmt --check && cargo test --locked && cargo build --locked)
cd app
flutter pub get
flutter analyze
LD_LIBRARY_PATH="$PWD/../core/target/debug" flutter test
```

The [workflow](.github/workflows/check.yml) is the reference for platform builds. For Windows x64 use the MSVC Rust toolchain, Visual Studio Desktop development with C++ and Flutter's Windows prerequisites.

```powershell
cd core
cargo build --release --locked
cd ../app
flutter build windows
```

For a local Android ARM64 test APK on an x64 Linux host install JDK 17 and the Android SDK and NDK. Set ANDROID_NDK_HOME to the installed NDK directory.

```sh
rustup target add aarch64-linux-android
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android31-clang"
(cd core && cargo build --target aarch64-linux-android --release --locked)
install -Dm755 core/target/aarch64-linux-android/release/libhopferry.so app/android/app/src/main/jniLibs/arm64-v8a/libhopferry.so
cd app
flutter build apk --debug --target-platform android-arm64
```

## Announcing a release

The app version lives in `app/pubspec.yaml`, `app/lib/settings.dart` and `core/Cargo.toml`. Raise them together. Build on main, run the Windows startup check on that build, then make a draft release whose tag starts with the same number, such as `v0.4.0-preview.1`. The [staging workflow](.github/workflows/stage.yml) verifies the downloads, adds their checksums and signs `update.json` with the `UPDATE_SIGNING_KEY` secret. Once the release is public and linked from the website, copy that `update.json` into `docs/version.json`. Existing installations then offer the update, so change it last.

## Documentation

The project website lives in `docs/`. It uses static HTML, CSS, JavaScript and local assets. Check narrow screens, keyboard navigation and reduced motion. Keep descriptions of delivery, privacy and hardware limitations in sync with [the protocol notes](PROTOCOL.md).
