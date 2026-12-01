# Thabbit project handoff

Last verified: 2026-11-14 (Europe/Paris)

**Current verified Android release artifact: 0.1.11 (13), 2026-11-14.**
The signed upload is `release/thabbit-0.1.11-build13.aab` (216,009,462 bytes;
SHA-256 `49c14df7ca4585dea47956cec06dbc23113e830f19e4153688ca083672e2aabd`).
Manifest, bundle structure, consistent upload signature, complete ARM32/ARM64
native libraries, 16 KB ELF alignment and all six protected assets pass
verification. All 130 Flutter tests pass, analysis of `lib`/`test` is clean,
and formatting/whitespace checks pass. See
[`docs/ANDROID_RELEASE_0_1_11.md`](docs/ANDROID_RELEASE_0_1_11.md).

**Listening swipe correction (included in 0.1.11+13):** the owner confirms
the updated app is installed and its arrows work, but swiping fails.
New regressions reproduce short, slow swipes snapping back and playback
updates interrupting an ongoing drag. Listening now commits one complete
page on release, using the arrows' navigation method, and suspends following
while swiping. Physical left advances and right returns; Arabic content,
seeking, page limits and manual-follow behavior are retained. The walkthrough
is updated. All nine focused listening checks pass, including short swipes
through the actual HifdhApp playback route. The verified build-13 AAB contains
this correction; build 12 is retained unchanged. No Play upload, website
deployment or new APK generation was performed. The default APK remains
build 11. Retest the new AAB on the affected phone through Play testing.

**Previous verified Android release artifact: 0.1.10 (12), 2026-11-14.** The
owner requested an AAB containing the latest navigation and page-82 word
substitution changes. The signed, verified upload is
`release/thabbit-0.1.10-build12.aab` (216,000,386 bytes; SHA-256
`d7879b1b53ed6fcb1831c02f064533878e349c872eb250cf2d88aa9e4d669fe3`).
Manifest, bundle structure, signature, complete ARM32/ARM64 native libraries,
16 KB ELF alignment and all six protected assets pass verification. The
build-12 functional suite passes 127 tests with clean analysis. Five error
confirmations and the Samsung native startup fix are retained. See
[`docs/ANDROID_RELEASE_0_1_10.md`](docs/ANDROID_RELEASE_0_1_10.md).
Previous release files are retained. No Play or website deployment was
performed. No new APK was requested/generated; the default APK remains build 11.

**Tafsir/listening navigation follow-up (2026-11-14):** at the owner's
request, the left arrow now advances and the right arrow returns in both
the ayah tools and Mushaf listening. Quick left/right swipes on the ayah
card or tafsir text advance/return; held text selection is retained. Mushaf
listening's left-forward swipe is verified and its arrows now agree. The
walkthrough describes these directions. See
[`docs/ANDROID_MUSHAF_LISTENING.md`](docs/ANDROID_MUSHAF_LISTENING.md).
The main reader's navigation, playback following and offline behavior are
retained. This and the word-substitution guard below are now included in the
verified `0.1.10+12` AAB; the previous build-11 release file is retained.
All 127 Flutter tests pass; static analysis of `lib`/`test`, formatting and
`git diff --check` are clean. Verification logs are
`build/android-followup-full-tests.log` and `build/android-followup-analysis.log`.

**Page-82 word-substitution source correction (2026-11-14):** the owner
reports `حليم` being accepted for the final `حكيم`. The matcher accepted
their 0.75 similarity above its 0.72 threshold; phrase-boundary repair could
also erase the distinction. A narrow guard now protects this pair in both
matching paths, including joined/article/tanwin forms. The five-confirmation
rule and the rollback below are retained. Three tracker regressions and a
full page-82 warning/log/vibration-channel widget regression pass. See
[`docs/ANDROID_HAKIM_HALIM.md`](docs/ANDROID_HAKIM_HALIM.md) for verification
and the unknown-device-transcript limitation. The guard is now packaged in
the verified `0.1.10+12` AAB; existing build-11 artifacts do not include it.

**Latest Android feedback and rollback (2026-11-14):** the tester
reports that التسميع now runs, but reports no mistake alert with vibration
enabled. The owner's screenshot shows detection working on his own phone;
the tester's visual warning and Settings vibration-test results are pending.
At the owner's explicit request, the subsequent local mistake-detection
changes have been reverted: five confirmations, the original fast-path
evidence handling and the original handling of already revised words are
restored. The six tests specific to that withdrawn behavior and its added
walkthrough wording have been removed. Verification of the restored code is
recorded in [`docs/ANDROID_MISTAKE_ALERTS.md`](docs/ANDROID_MISTAKE_ALERTS.md).
All 119 Flutter tests pass and static analysis of `lib`/`test` is clean.
Version remains `0.1.9+11`; the existing signed build-11 artifacts were never
replaced. No new release was built or published. The native ARM32 correction
and all earlier feature work are retained.

**Android follow-on update (2026-11-08):** the owner confirmed production is
`0.1.1` build `3`. The working tree now contains Android `0.1.9` build `11`,
with the walkthrough, recognition performance work, readability changes and
review-requested tools documented in
[`docs/ANDROID_REVIEW_UPDATE.md`](docs/ANDROID_REVIEW_UPDATE.md).

**Current ARM32 crash correction (2026-11-09):** the owner supplied build-10
diagnostics and a native SIGBUS stack from Samsung SM-M135F / Android 14.
The faulting instruction and native build ID match the shipped ORT 1.23.0
library and its known CSE scalar-attribute alignment bug (#27311/#27312).
Build 11 excludes only CommonSubexpressionElimination in 32-bit processes,
retaining other graph optimizations and the existing ARM32 memory policy.
ARM64 defaults and all protected assets are preserved. See
[`docs/ANDROID_SIGBUS_0_1_9.md`](docs/ANDROID_SIGBUS_0_1_9.md) for evidence,
verification and release results. All 119 Flutter tests and four Android host
tests pass, with clean analysis. ARMv7/API24 native probe runs initialize and
transcribe the same 3-second passage with identical CTC IDs before/after CSE
exclusion and both exit cleanly. The emulator does not reproduce the phone's
original SIGBUS, so real Samsung retesting is still required. The signed and
verified open-test upload is `release/thabbit-0.1.9-build11.aab`; no Play or
website deployment was performed by this work.

**Previous open-test crash investigation:** the owner reports publishing
`0.1.7` build `9` to open testing. The Samsung SM-E135F / m13 tester can now
install it but reports that starting التسميع closes the app after seconds.
The cause is unconfirmed without the crash stack or that device. The current
`0.1.8` build `10` candidate reduces ARMv7 memory retention, reuses input
memory, handles Java allocation failures and adds local copyable diagnostics.
The signed AAB/APK pass package checks for both ABIs; 118 full-suite Flutter
tests plus two focused tests and two Android buffer host tests pass, with
clean analysis. The versioned upload copy is `release/thabbit-0.1.8-build10.aab`.
Successful recognition on the affected Samsung remains unverified.
See [`docs/ANDROID_RECOGNITION_CRASH_0_1_8.md`](docs/ANDROID_RECOGNITION_CRASH_0_1_8.md).
No new Play release or website deployment has been performed by this work.
Earlier statements below that nothing was published describe previous work;
they are superseded by the owner's report of the build-9 open test.

The review-update document records the previous 81 passing tests and build-4 verification.
The ayah tafsir, preferred-reciter and offline-download follow-on is described
in [`docs/ANDROID_AYAH_TOOLS.md`](docs/ANDROID_AYAH_TOOLS.md), with its separate
verification results (93 passing tests, clean analysis, signed/16 KB verified
arm64 APK) and physical-device checks. The snapshot details below describe the
original handoff; preserve its existing iOS/App Store changes.

**Current listening/search behavior:** see
[`docs/ANDROID_SURAH_DOWNLOADS.md`](docs/ANDROID_SURAH_DOWNLOADS.md).
Whole-surah downloads for all three reciters replace individual-ayah downloads
and streaming. Passage ranges and repeat work from the local cache. Search is
typed-only; audio/tafsir Settings entries are removed. Onboarding and both
privacy-policy sources are updated. The briefly considered full-Quran audio
bundle was cancelled by the owner and is not part of the app.

**Mushaf during listening:** see
[`docs/ANDROID_MUSHAF_LISTENING.md`](docs/ANDROID_MUSHAF_LISTENING.md).
Starting playback opens the existing full Mushaf page with the current ayah
highlighted and automatically follows recording/page changes. Listening
controls, pause, repeat, manual page browsing and return to current tafsir
remain available. Tafsir's right arrow advances; its left arrow goes back.
Onboarding describes this behavior. Download/privacy behavior is unchanged.
The full suite passes 107 tests, analysis is clean, and the signed arm64
build-7 APK passes signature, 16 KB alignment and packaged-asset checks.
Real-device playback checks remain outstanding; nothing has been published.

**Revision page endings:** see
[`docs/ANDROID_REVISION_PAGE_END.md`](docs/ANDROID_REVISION_PAGE_END.md).
Normal revision now turns to the next page when its ending is recognized,
even if earlier words remain unrecited. Only recognized words count toward
coverage; incomplete page attempts stay incomplete in session history.
Memorization challenges keep their existing completion requirements.
The current suite passes 114 tests and analysis is clean. The signed arm64
build-8 package passes APK Signature Scheme v2 and 16 KB ZIP alignment checks.
Real-device microphone/page-turn timing still needs verification.

**32-bit Android compatibility:** see
[`docs/ANDROID_32BIT_COMPATIBILITY.md`](docs/ANDROID_32BIT_COMPATIBILITY.md).
The Galaxy M13/F13 `m13` / SM-E135F report lists only `armeabi-v7a, armeabi`,
so the original ARM64-only release was excluded by Google Play. Build 9 adds
`armeabi-v7a` alongside `arm64-v8a` and removes the ARMv7 packaging exclusion.
Release commands must include both Flutter ARM targets. The package verifier
checks full Flutter/ONNX/JNI library sets for each ABI rather than assuming
that changing the manifest/filter alone produces a runnable app.
The build-9 AAB and universal APK are signed and verified, all 114 tests pass,
and analysis is clean. Bundletool produces matching install sets for both the
reported ARMv7/API34 profile and an ARM64-only/API35 profile. Both ABIs contain
all six correct native libraries; protected assets remain unchanged. The Play
Console upload/targeting check and real Samsung installation/inference test
remain to be done. Nothing has been published.

**Play update preparation:** see
[`docs/PLAY_STORE_UPDATE_0_1_7.md`](docs/PLAY_STORE_UPDATE_0_1_7.md).
The public privacy URL was checked and still served the 2 September policy.
The standalone website HTML had been missed when Markdown/in-app text was
updated earlier; `docs/privacy-policy/index.html` and the ignored static
export are now corrected locally. They still need website deployment.
Arabic/English release notes (273/330 characters) are prepared under
`store-assets/google-play/`. EveryAyah IP/request logging, retention and use
are unverified; do not assume a final no-collection/no-sharing Data safety
answer from local-only microphone processing. No Console or website changes
have been published.

This document is the starting point for another engineer or coding model taking
over **Thabbit / ثَبِّتْ — Warsh ʿan Nāfiʿ**. It describes the current working
tree, the bundled offline recognition model, the Quran assets, the release
configuration, and the constraints that must not be lost during future work.

## 1. Snapshot identity

| Item | Value |
| --- | --- |
| Repository | `https://github.com/ismaildaoudi21/thabbit.git` |
| Branch | `main` |
| Base commit | `d1a87c7f11e3a3e198155cee00fabb0903097d2f` |
| Flutter package | `quran_warsh_hifdh` |
| App version | `0.1.1+4` |
| Flutter verified with | `3.44.8` stable |
| Dart verified with | `3.12.2` |
| Android application ID | `com.iddigitals.quran_warsh_hifdh` |
| Android minimum SDK | 24 |
| iOS bundle ID | `com.iddigitals.quranWarshHifdh` |
| iOS deployment target | 16.0 |
| iOS device family | iPhone only (`TARGETED_DEVICE_FAMILY = 1`) |
| Owner/credit used in the app | `ID Digitals — إسماعيل داودي` |

The archive containing this document includes the current working tree, not
only the base Git commit. At handoff time the intentional local changes were:

- modified `.gitignore`;
- modified `ios/Runner.xcodeproj/project.pbxproj`;
- modified `pubspec.yaml`;
- untracked App Store assets under `store-assets/app-store/`;
- untracked App Store screenshot generators under `tools/`.

Do not discard these changes when resuming work. Inspect them with `git status`
and `git diff` before making broad edits.

## 2. What the product is

Thabbit is an Arabic-first, offline-first Quran revision and memorisation app
for the **Warsh ʿan Nāfiʿ** reading. It displays the complete bundled Warsh
Mushaf, listens to recitation locally, transcribes short rolling audio windows
with an ONNX CTC model, and maps the transcript back to the exact Quran words
shown on the current page.

The app currently provides:

- the complete 114-surah, 6,214-ayah bundled Warsh text;
- canonical reader navigation across 604 displayed pages, 60 hizbs, quarters,
  halves, eighths, surahs, and direct page entry;
- exact KFGQPC Warsh display text and matching font;
- on-device microphone capture and inference with no network dependency;
- one-word recognition and immediate highlighting when the word is
  unambiguous;
- strict, monotonic progress that does not silently skip an unresolved word;
- delayed mistake marking so temporary CTC revisions do not flash red;
- scoped repairs for observed Warsh/CTC boundary forms, including selected
  naql, nūn idghām, iqlāb, and mīm idghām contexts;
- hiding/revealing words or ayahs for revision;
- revision plans, memorisation challenges, progress percentages, streaks,
  session history, and mistake history stored locally;
- light/dark mode with persistence across app restarts;
- in-app privacy policy, sources, credits, and safety wording.

All user progress is local. Audio is processed in memory and is not persisted.
The Android manifest requests microphone and vibration permissions. iOS has a
microphone usage description in `ios/Runner/Info.plist`.

## 3. Safety and product claims

This is a **revision aid**, not a qualified Quran teacher, tajwid authority, or
scholarly certification tool. Do not change the product copy to claim otherwise.

The runtime tajwid layer only supplies compact recognition context. It does not
measure makhraj, madd duration, ghunnah quality, or all valid Warsh faces. Model
metrics are engineering measurements and cannot establish recitation
correctness.

Never deliberately alter Quran source text to make a test pass. If a test or
recognition rule conflicts with the bundled source, verify the source and fix
the code/test around the immutable source text. Preserve Arabic text as UTF-8.

## 4. Critical redistribution warning

The ZIP is intended for **private development handoff**. It contains the
deployed ONNX model because it is necessary to continue the app, but the
repository audit has not confirmed all rights required to redistribute the
reciter-derived weights publicly.

Before publishing this source archive or the model:

1. choose and add a licence for the original project code;
2. confirm KFGQPC text/font redistribution terms;
3. confirm recording and derivative-weight rights for the Warsh recordings;
4. retain attribution for the source FastConformer checkpoint and dependencies;
5. complete the checklist in `THIRD_PARTY_NOTICES.md`.

Read `THIRD_PARTY_NOTICES.md` before any public repository or model release.
The raw training recordings, private manifests, full training artifacts, Apple
credentials, Android keystore, passwords, and generated store binaries are
intentionally not included in the handoff ZIP.

## 5. Verified state

The following commands were run successfully on this snapshot:

```text
flutter pub get
flutter analyze
flutter test
```

Results on 2026-11-08:

- static analysis: **no issues found**;
- Flutter tests: **72 passed**;
- dependency resolution: successful;
- 40 newer package versions were reported, but they are outside the current
  compatible constraints and were not upgraded during handoff.

An Android release had passed in earlier project work. A fresh Android/iOS
release build was not needed for packaging this handoff. Rebuild before the
next store submission.

## 6. Quick start

### Flutter app

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

For Android release output:

```sh
flutter build appbundle --release --target-platform android-arm,android-arm64
flutter build apk --release --target-platform android-arm,android-arm64
python tools/verify_android_packages.py build/app/outputs/bundle/release/app-release.aab build/app/outputs/flutter-apk/app-release.apk
```

Android release signing needs a local `android/key.properties` and upload
keystore. Neither is in the archive. Do not commit them.

For iOS, use macOS with Xcode and an Apple Developer/App Store Connect account:

```sh
flutter pub get
flutter build ipa --release
```

The current target is iPhone-only. App Store Connect may retain older iPad
screenshot requirements if a previously uploaded build supported iPad; upload
a new iPhone-only build and select it for the version, or keep compliant iPad
screenshots if Apple still requires them.

### Research package

The model-independent CTC aligner and acoustic-model tooling are under
`research/`:

```sh
cd research
python -m venv .venv
python -m pip install -e ".[dev]"
python -m pytest
python -m ctc_alignment --help
```

For model preparation/training/export dependencies use:

```sh
python -m pip install -e ".[dev,model,export]"
```

Do not start a real training run until the data paths, rights, review state, and
GPU configuration have been checked. See `research/MODEL_TRAINING.md`.

## 7. Important file map

| Path | Purpose |
| --- | --- |
| `lib/main.dart` | App bootstrap, theme persistence, reader UI, navigation, recognition session, revision plans, progress dashboard, privacy and credits screens. |
| `lib/core/audio/` | PCM16 microphone capture, 20 ms frame creation, Android audio-source recovery. |
| `lib/core/quran/` | Source-locked Warsh Quran parsing and Mushaf navigation. |
| `lib/core/recognition/onnx_recitation_recognizer.dart` | ONNX Runtime session, tensor input, greedy CTC output decoding. |
| `lib/core/recognition/recitation_progress_tracker.dart` | Transcript-to-page alignment, single-word progress, mistake evidence, Warsh/ASR boundary repairs. |
| `lib/core/recognition/tajwid_context.dart` | Compact source-derived context for strictly scoped acoustic boundary repairs. |
| `lib/core/recognition/rolling_audio_buffer.dart` | In-memory 16 kHz mono rolling window. |
| `lib/core/progress/user_progress.dart` | Local progress schema, sessions, plans, mistakes, and SharedPreferences store. |
| `assets/quran/warsh/` | Exact Quran text and navigation data. |
| `assets/models/warsh_ctc_mobile/` | Deployed ONNX model and CTC vocabulary. |
| `third_party/record_platform_interface/` | Local compatibility override for OEM byte arrays returned as `List<int>`. |
| `test/` | PCM, recognition, Warsh boundary, Quran integrity, persistence, and widget tests. |
| `research/src/` | Offline aligner and model preparation/training/evaluation/export code. |
| `research/config/` | Example and accepted model pipeline configurations. |
| `marketing/` and `store-assets/` | Marketing artwork, posts and store-listing images. Kept on the developer's PC only, not in the repository (see `.gitignore`). |
| `tools/` | Asset and App Store screenshot generation helpers. |
| `web/` | Flutter web runner; useful as UI preview, not as the supported ONNX runtime target. |
| `docs/` | Website/legal/technical documents and generated documentation assets. |

Start with `README.md`, then read `MODEL_AND_APP_GUIDE.md` and
`PROJECT_PROGRESS.md`. For deeper model provenance and decisions read
`OPEN_SOURCE_TECHNICAL_REPORT.md`, `COMPLETE_MODEL_AND_ALGORITHM_COURSE.md`,
`research/MODEL_TRAINING.md`, `WARSH_PRONUNCIATION_AUDIT.md`, and
`FULL_TAJWEED_AUDIT.md`.

## 8. Runtime audio and recognition pipeline

The live path is:

```text
microphone
  -> 16 kHz mono signed little-endian PCM16
  -> fixed 20 ms AudioFrame chunks
  -> latest 1–6 seconds in RollingAudioBuffer
  -> approximately 0.5-second inference cadence
  -> ONNX FastConformer CTC logits
  -> greedy CTC token collapse using vocab.json
  -> Arabic transcript normalization/boundary repair
  -> constrained alignment against words on the current Mushaf page
  -> accepted, pending, or repeatedly observed wrong word
  -> local progress persistence and UI highlighting
```

Important behavioral invariants:

- inference requests must not overlap;
- only the newest six seconds remain in memory;
- recognition may begin after one second of audio;
- a clear single word may establish or advance progress;
- an ambiguous repeated word must not choose an arbitrary occurrence;
- progress must not jump across an unresolved word;
- a possible mistake needs five consistent observations;
- an intervening recognition clears unconfirmed error evidence;
- exact Warsh forms must remain strict where Hafs differs (for example the
  `ملك` position tested in the suite).

The local `record_platform_interface` override is intentional. Some Android OEM
codecs return EventChannel bytes as `List<int>` instead of `Uint8List`; the
upstream cast can terminate microphone streaming. Do not remove the override
unless the upstream package has been verified on affected devices.

## 9. Bundled model

| Item | Value |
| --- | --- |
| Model file | `assets/models/warsh_ctc_mobile/model.int8.onnx` |
| Model bytes | 175,830,769 |
| Model SHA-256 | `797D5706C8577DEE3C877F0120CE5065B6DDF901F2245D5CA1FB09CC9DF03C68` |
| Vocabulary file | `assets/models/warsh_ctc_mobile/vocab.json` |
| Vocabulary SHA-256 | `1AB1E51D87EC2A2A5081A147712375B97CD3F010D4BBE2B45571D0E82FCBB93A` |
| Architecture | Experimental ~114.6M-parameter Quran FastConformer CTC |
| Export | Partially dynamic-INT8 ONNX |
| Runtime | `flutter_onnxruntime` on CPU; 2 intra-op threads, 1 inter-op thread |
| Input | One tensor shaped `[1, waveformSamples]`, float32 normalized audio |
| Output | One tensor shaped `[1, frames, vocabularySize]` |
| Decoder | Greedy per-frame argmax followed by CTC collapse |

Recorded experimental measurements:

- 9.68% character error rate on the speaker-disjoint validation subset;
- 12.57% character error rate on 277 untouched Yassin Al-Jazaery clips of at
  most ten seconds;
- critical Al-Fatihah check produced `ملك يوم الدين`.

The deployable ONNX graph and vocabulary are included. Raw recordings and the
full trainable checkpoint directory are not. The archive still contains the
training, evaluation, alignment, and export source code so a future authorized
dataset can be prepared and trained reproducibly.

## 10. Quran and visual asset integrity

| Asset | Bytes | SHA-256 |
| --- | ---: | --- |
| `assets/quran/warsh/warsh_quran_v10.json` | 6,893,946 | `6F8883EE675E54A9A111623C3009E8AF1D4168B04B4AC06166870BE59078AD1D` |
| `assets/quran/warsh/warsh_navigation_v1.json` | 88,008 | `FD82B9B357ACA57E00F3D840CDA2601C3A48299C6A4A37DFEA9DA8614CB348B4` |
| `assets/fonts/warsh.10.ttf` | 256,048 | `E6347A1B4CF0CA32E9CB187A7DB8C9ECEE0D5E384269CA6A943373A34FF747FB` |
| `assets/branding/thabbit_app_icon.png` | 189,158 | `715877C530413759BC9177DD72166AE954B973D3001CE27A1898CEAF0A983361` |

The displayed Quran is sourced from KFGQPC Warsh Unicode v0.10 and rendered
with its matching font. Keep display text separate from normalized model text.
The source JSON is the display authority; normalization belongs in recognition
code and derived artifacts only.

Marketing/App Store compositions must use real screenshots without changing
the Quran text rendered inside those screenshots. Existing generation scripts
can resize/frame screenshots, but generated Arabic headings must be visually
inspected for clipping, shaping, safe margins, and correct iPhone chrome.

## 11. Persistence and privacy

`SharedPreferences` stores theme choice, reader position, reveal/progress state,
revision plans, sessions, streaks, mistakes, and vibration preference. Review
`UserProgressSnapshot` migrations before changing stored keys or JSON fields.

The app does not require an account, backend, analytics SDK, or network access
for core operation. Do not add data collection silently. If future work adds a
backend, analytics, crash reporting, ads, or cloud recognition, update both the
in-app privacy policy and `appthabbit.com/privacy-policy` before release.

## 12. Store and release state

- Google Play package: `com.iddigitals.quran_warsh_hifdh`.
- Apple bundle: `com.iddigitals.quranWarshHifdh`.
- Current iOS project target: iPhone only, iOS 16.0+.
- App Store Connect Arabic listing and screenshots have been prepared under
  `store-assets/app-store/`.
- The repository does not contain Apple API keys, certificates, provisioning
  profiles, Android passwords, or an Android upload keystore.
- Existing `android/key.properties` on the original workstation was excluded
  because it contains secrets.

For each new store build, increment the build number in `pubspec.yaml`, then
re-run analysis/tests and build with the correct signing environment. Store
publishing is not complete merely because Codemagic reports “Publishing
artifact”; verify that the upload step explicitly sent the IPA to App Store
Connect and wait for Apple processing before selecting it in the version page.

## 13. Known limitations and high-value next work

1. Obtain qualified Warsh review of display extraction, model normalization,
   naql/iqlāb handling, and representative live-recitation behavior.
2. Confirm all redistribution rights and add a project licence.
3. Measure inference latency, memory, thermal behavior, and accuracy on a wider
   range of physical low/mid/high Android devices and recent iPhones.
4. Add timestamped acoustic/phoneme scoring only if the product later claims
   detailed tajwid feedback; text-only context is insufficient.
5. Continue tests for repeated words, pause/restart recovery, long silence,
   self-correction, and boundary cases without weakening global strictness.
6. Refactor `lib/main.dart` incrementally into feature widgets/controllers once
   behavior is protected by tests; avoid a risky all-at-once rewrite.
7. Re-evaluate dependency upgrades separately, especially ONNX Runtime and
   `record`, on real devices.
8. Keep model size in mind: the 175.8 MB graph dominates APK/IPA size.

## 14. Change protocol for Quran/recognition work

When changing recognition or Quran behavior:

1. reproduce the issue with exact surah/ayah/page and observed transcript;
2. verify the immutable Warsh source text and its expected spoken form;
3. add a narrow regression test before changing matching logic;
4. prefer context-specific normalization over broad global substitutions;
5. reject Hafs-only forms at genuine Warsh differences;
6. run the entire `flutter test` suite, not only the new test;
7. have a qualified Warsh reviewer assess religious/phonetic conclusions.

Never add intentionally wrong Quran words to tests as convenient placeholders.

## 15. Suggested prompt for the next coding model

Copy the following into the next model together with this project directory:

```text
You are continuing the Thabbit Flutter project. Read PROJECT_HANDOFF.md,
README.md, MODEL_AND_APP_GUIDE.md, PROJECT_PROGRESS.md, and
THIRD_PARTY_NOTICES.md before editing. Preserve the exact UTF-8 KFGQPC Warsh
Quran source; never change Quran text merely to satisfy a test. Treat the app as
a revision aid, not a tajwid authority. Keep all recognition offline and do not
persist microphone audio. Preserve the local record_platform_interface OEM fix
unless verified upstream. Inspect git status and the uncommitted iOS/App Store
asset changes first. Before delivering code, run flutter analyze and the full
flutter test suite. If a request concerns Warsh pronunciation or Quran text,
state what is source-verified and what still needs qualified review. Do not
publish or redistribute the bundled reciter-derived model until the rights
checklist in THIRD_PARTY_NOTICES.md is resolved.
```

## 16. Archive exclusions

The handoff ZIP deliberately excludes:

- `.git/` history and local Git metadata;
- Flutter/Dart/Gradle/Xcode build caches and generated binaries;
- `android/key.properties`, `android/local.properties`, keystores, Apple keys,
  certificates, provisioning profiles, and environment secrets;
- APK, AAB, IPA, old ZIP, and release-output files;
- Python virtual environments, package caches, raw recitation audio, private
  manifests, training artifacts, and evaluation recordings;
- duplicate generated website screenshots and local editor/cache files.

After extracting, run `flutter pub get` to regenerate dependency metadata. If
Git history is needed, clone the remote separately and overlay this working
tree after reviewing its changes.
