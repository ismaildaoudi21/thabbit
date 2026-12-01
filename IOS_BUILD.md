# Building Thabbit for iPhone without a Mac

This copy of the project is prepared for an **iPhone-only** iOS build
(iOS 16.0+, `TARGETED_DEVICE_FAMILY = 1`, bundle ID
`com.iddigitals.quranWarshHifdh`). The build runs on a cloud Mac.

## What was changed for iOS

| Area | Change |
|---|---|
| Native channels | `ios/Runner/ThabbitNativeChannels.swift` registers `thabbit/ayah_audio`, `thabbit/device_feedback` and `thabbit/external_links`, matching `MainActivity.kt`. Before this, these channels did nothing on iPhone. |
| Surah audio | `ios/Runner/AyahAudioPlayer.swift` ports `AyahAudioPlayer.kt`: whole-surah ZIP download from EveryAyah, per-file MD5 checks, local-only playback, repeat, seek and the same status keys. Files are kept in Application Support and excluded from iCloud backup. Playback pauses on calls or interruptions and when headphones are unplugged. |
| Recognition | No native code is needed. On iOS the Dart code already uses the `flutter_onnxruntime` plugin. The `thabbit/local_ctc` channel is Android-only, and the Settings diagnostics entry is hidden on iOS. |
| Microphone | `record_audio_capture.dart` gets an `IosRecordConfig` with the same policy as Android: built-in mic, no Bluetooth hands-free input. It also allows haptics while recording so the mistake vibration still works. |
| iPhone only | The iPad orientation list is removed from `Info.plist`, and the iPad slots and images are removed from `AppIcon.appiconset`. |
| App Store | `ITSAppUsesNonExemptEncryption = false` (the app uses only HTTPS), plus an app `PrivacyInfo.xcprivacy` (no tracking and no collected data, which matches the Play listing; check it against your App Store privacy answers). |
| Xcode project | The new files are added to the Runner target. The broken `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = AppIcon` value is fixed to `YES`. |
| CI | `codemagic.yaml` (recommended) and `.github/workflows/ios-unsigned.yml` (alternative). |
| ONNX package workaround | `tools/ios/use_local_onnxruntime_spm.py` runs before each iOS build. `download.onnxruntime.ai` currently serves a certificate for another domain, so Xcode can't download the unused `onnxruntime_extensions` binary. The script points the plugin at a copy of the same Swift package without that binary, and the ONNX Runtime binary itself still comes from GitHub with its checksum. Remove the script and its CI steps once that host serves a valid certificate again. |

All iOS plugins (`flutter_onnxruntime`, `record_ios`, `shared_preferences`,
`wakelock_plus`, `package_info_plus`) support Swift Package Manager, so no
Podfile or CocoaPods step is needed.

## Option A: Codemagic (recommended)

Codemagic gives personal accounts **500 free macOS M2 build minutes per
month**. One build should take roughly 15 to 30 minutes.

### 1. Put the code on GitHub

This folder is a copy of the `ismaildaoudi21/thabbit` repository, and its
changes are not committed. Commit them and push to a branch (for example
`ios`) or to a new repository. The ONNX model is tracked with **Git LFS**, so
the push must include the LFS object (`git lfs push --all origin` if needed).
Every CI build downloads about 176 MB of LFS data from GitHub.

### 2. Test build, no Apple Developer account needed

1. Sign up at <https://codemagic.io> with GitHub and add the repository.
2. Codemagic finds `codemagic.yaml`. Start the workflow
   **"iPhone - unsigned IPA (sideload test)"** on your branch.
3. Download `thabbit-unsigned.ipa` from the build's artifacts.
4. Install it from Windows with **Sideloadly** (<https://sideloadly.io>). It
   needs iTunes and iCloud for Windows (the versions from apple.com, not the
   Microsoft Store versions). Sideloadly signs the IPA with your free Apple ID.
5. On the iPhone, trust the profile under **Settings → General → VPN &
   Device Management**, then turn on **Settings → Privacy & Security →
   Developer Mode**.

A free Apple ID signature lasts **7 days** and allows at most 3 sideloaded
apps. Re-sign the app with Sideloadly when it expires.

### 3. Real distribution with TestFlight and the App Store

This needs the **Apple Developer Program ($99/year)**.

1. At <https://developer.apple.com/account/resources/identifiers>, register
   the App ID `com.iddigitals.quranWarshHifdh`. Microphone access needs no
   extra capability.
2. In App Store Connect, create the app with that bundle ID. Copy its
   **Apple ID** (General → App Information) into `APP_STORE_APPLE_ID` in
   `codemagic.yaml`.
3. In App Store Connect → Users and Access → Integrations, create an **API
   key with App Manager access**. Download the `.p8` file once and note the
   Issuer ID and Key ID.
4. In Codemagic → Team settings → Integrations → **Developer Portal**, add the
   key and name it `Thabbit ASC key`. That is the name `codemagic.yaml` uses.
   You can change both, but they must match.
5. In Codemagic → Code signing identities, **generate an iOS Distribution
   certificate** with that key, then **fetch the App Store profile** for the
   bundle ID.
6. Run **"iPhone - signed build to TestFlight"**. The build number is the
   latest TestFlight build plus one, and the IPA goes to TestFlight
   automatically.

## Option B: GitHub Actions

`.github/workflows/ios-unsigned.yml` builds the same unsigned IPA on a GitHub
macOS runner. Start it from the repository's **Actions → iOS unsigned build →
Run workflow**, then install the artifact with Sideloadly as above. macOS
minutes are free for public repositories. Private repositories use the plan's
included minutes, and macOS minutes count at a higher rate. Signed TestFlight
builds are easier with Codemagic.

## Not verified yet

This work was done on Windows. **None of the Swift code has been compiled**,
and the app has not been run on an iPhone. The first Codemagic build is the
compile check. On a real device, test at least:

- recitation (model load time and memory with the 176 MB model, first word
  highlighting) on an older iPhone as well as a recent one;
- the mistake vibration during recitation;
- download, play, repeat, seek, cancel and delete of a large surah
  (Al-Baqarah) for each reciter;
- the privacy-policy and credits links.

If App Store Connect still asks for iPad screenshots, it is because an
earlier build supported iPad. Upload this iPhone-only build and select it for
the version.
