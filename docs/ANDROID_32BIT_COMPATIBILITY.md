# Android 0.1.7 build 9 — Galaxy M13/F13 ARMv7 compatibility

The supplied Google Play device-catalog entry identifies `m13` / `m13dd`,
SM-E135F (Galaxy F13, reported as an M13 variant), Android 14 / SDK 34,
450 dpi and ABIs **armeabi-v7a, armeabi**. This Android userspace can run
32-bit ARM app binaries. Its 64-bit-capable Exynos CPU does not mean that
the installed operating system exposes `arm64-v8a` to apps.

## Cause and correction

The app's Gradle configuration explicitly selected only `arm64-v8a` and
excluded `lib/armeabi-v7a/**`. The build-8 APK confirms native code for
`arm64-v8a` only. The reported device has no matching ABI, so Play excludes
the app. Android 14 exceeds the app's minimum SDK 24; raising or lowering
that minimum would not resolve this architecture mismatch.

Build 9 adds `armeabi-v7a` while retaining `arm64-v8a`. Packaging now excludes
only x86/x86_64 libraries. The installed ONNX Runtime Android 1.23.0 AAR
already includes both ARM ABIs, including `libonnxruntime.so` and its Java
JNI bridge, so no inference dependency replacement is needed.

Each ABI must contain all six native libraries: Flutter engine, Dart AOT app,
Dart JNI bridge, shared-preferences counter, ONNX Runtime and ONNX Java JNI.
Do not publish a package with only third-party ARMv7 libraries and no ARMv7
Flutter engine/app: that would advertise support and then fail at launch.

## Build and verify

```powershell
flutter build appbundle --release --target-platform android-arm,android-arm64 --no-pub --dart-define=THABBIT_ANDROID_RELEASE=0.1.7+9
flutter build apk --release --target-platform android-arm,android-arm64 --no-pub --dart-define=THABBIT_ANDROID_RELEASE=0.1.7+9
python tools/verify_android_packages.py build/app/outputs/bundle/release/app-release.aab build/app/outputs/flutter-apk/app-release.apk
```

The AAB is the Play upload artifact. Play delivers the appropriate architecture
to each device. The APK contains both ARM architectures for direct testing;
it is larger because both sets are included. Neither output bundles reciter
audio. Quran text/font/model/resource assets, SDK minimum, application ID,
signing configuration, recognition behavior and privacy behavior are unchanged.
Existing iOS/store work is preserved.

`tools/verify_android_packages.py` checks the actual archives for complete ABI
sets, ELF class/machine, load alignment, native shared-library dependencies,
the six protected asset hashes, and absence of bundled MP3 recordings. ARM64
libraries must retain 16 KB load alignment; ARMv7 is checked against a 4 KB
minimum. Both ABIs in this build actually have at least 16 KB load alignment.

Google bundletool 1.18.3 is downloaded from its official release and checked
against the release's SHA-256 digest. Device specs are checked in under
`tools/device_specs/`: the supplied Android-14 ARMv7 profile and an Android-15
ARM64-only profile. These are targeting simulations, not physical-device tests.
Local bundletool and generated APK sets stay under ignored `build/compatibility/`.

## Distribution and device checks

The current Play release remains incompatible until a corrected AAB is uploaded
and rolled out. Use an internal/closed test first and check the exact SM-E135F
catalog entry against that uploaded release. Confirm both ARMv7 and ARM64 users
remain targeted. A local AAB validation cannot confirm Play Console account,
country, exclusion or release-track settings.

Test installation, first launch, offline model initialization, a real recitation,
page following, background/foreground recovery and memory/performance on the
reported phone. No such phone is connected during this work. A 32-bit process
has a more limited address space, so package compatibility alone is not proof
that the large recognition model runs acceptably on that hardware.

No Play upload, rollout, external message or policy-site deployment is performed
by this change. The existing upload-key configuration is reused locally. Direct
APK signing may differ from the Play app-signing certificate when Play App
Signing is enabled; use the Play testing track for the authoritative update test.

## Suggested French response while awaiting rollout

Bonjour, merci pour votre signalement. La variante de votre Galaxy M13/F13
utilise une version 32 bits d'Android, tandis que notre version actuelle ne
prend en charge que le 64 bits. Nous préparons une mise à jour compatible.
Le problème vient de notre application ; aucune réinitialisation de votre
téléphone n'est nécessaire. Merci pour votre patience.

## Evidence

Verified on 2026-11-08:

- Full Flutter suite: **114 tests passed**. Static analysis: no issues.
- Official bundletool validation passes for the AAB. Its manifest declares
  version `0.1.7`, code `9`, min SDK `24`, target SDK `36`.
- The AAB and universal APK each contain all six required libraries for each
  ARM ABI. ELF class/machine, shared-library dependencies, all six protected
  asset hashes and absence of bundled audio pass verification. The verifier
  also rejects the previous ARM64-only APK when both ARM ABIs are required.
- Bundletool successfully creates a five-split install set for the supplied
  ARMv7 / API 34 / 450 dpi / French-Arabic profile, containing only ARMv7
  native code with all six correct ELF32 libraries. The reference ARM64-only
  API 35 profile produces four splits and all six correct ELF64 libraries.
  Targeting reports are under `build/compatibility/`.
- Estimated compressed device downloads from bundletool: ARMv7
  `175,927,233–175,927,235` bytes; ARM64 `177,065,264` bytes. The universal
  APK is larger because it includes both architectures.
- AAB JAR signature verification passes. A verifying JarFile read checks all
  393 payload entries with one consistent signer; its SHA-256 fingerprint
  matches the APK signer. APK Signature Scheme v2 verification and
  `zipalign -c -P 16 4` pass. All twelve native libraries retain at least
  16 KB load alignment.
- No Android device is attached; installation and recognition on actual
  ARMv7 Samsung hardware remain unverified. No Play release is uploaded.

| Artifact | Bytes | SHA-256 |
| --- | ---: | --- |
| `build/app/outputs/bundle/release/app-release.aab` | 215,973,898 | `1e9f977e22aba436e6227e5346675d507375f0c48417240774e75e5d065eaa7e` |
| `build/app/outputs/flutter-apk/app-release.apk` | 228,834,807 | `4750b1f4b33adb866d02962e6d928874ba0fd297cbffa70d2aedff399874cfb9` |

Full native/asset metadata is saved as UTF-8 JSON in
`build/compatibility/packages-verification.json`. Bundletool JAR SHA-256:
`a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29`,
matching the digest supplied by its official release.

Primary references:

- Android ABIs: https://developer.android.com/ndk/guides/abis
- Google Play filtering: https://developer.android.com/google/play/filters
- Flutter Android deployment: https://docs.flutter.dev/deployment/android
- ONNX Runtime Android builds: https://onnxruntime.ai/docs/build/android.html
- Google bundletool: https://github.com/google/bundletool/releases/tag/1.18.3
