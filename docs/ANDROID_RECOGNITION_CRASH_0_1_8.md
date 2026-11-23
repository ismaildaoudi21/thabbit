# Android recognition crash investigation — 0.1.8 (10)

Status: candidate for open testing, not a confirmed resolution of the reported
Samsung crash. Production was last confirmed as 0.1.1 (3). The owner reports
publishing 0.1.7 (9) to open testing; the affected tester can now install it,
but starting التسميع closes the app after a few seconds.

Affected profile: Samsung SM-E135F / m13, Galaxy M13/F13 variant, Android 14,
approximately 4 GB RAM, **32-bit Android userspace** (`armeabi-v7a, armeabi`).
Adding ARMv7 libraries resolved installation targeting; package inspection did
not establish that this large model runs correctly on that device.

## What is known and what is missing

The app initializes its 175,830,769-byte offline ONNX model before starting
microphone capture. Model creation and inference execute in native ONNX code
inside the app process. Kotlin catches ordinary exceptions and linkage errors;
before this candidate it did not catch `OutOfMemoryError`.

No tester crash stack, Android exit report, or connected Samsung is available.
Memory pressure and a native runtime failure are hypotheses, not diagnoses.
An upstream ARMv7 model-initialization SIGBUS report exists, but uses another
model and is **not evidence that our crash has the same cause**:
<https://github.com/microsoft/onnxruntime/issues/26772>.

## Candidate changes

- ARMv7 sessions disable the CPU arena, memory-pattern reservations and weight
  prepacking to reduce retained native memory. Graph optimization stays ALL;
  intra-op/inter-op thread counts stay 2/1. ARM64 keeps its previous settings.
- One bounded 384,000-byte direct input buffer serves all 1–6 second rolling
  windows. The visible buffer limit resets for each window, so a shorter
  recording cannot expose samples from a previous longer window.
- Java/direct-buffer `OutOfMemoryError` releases the session and returns
  `recognition-memory` to Dart. The UI stops capture and shows an Arabic memory
  message. A retry reloads the released session and vocabulary.
- This catch **cannot intercept a native SIGBUS/SIGSEGV/abort or a Linux OOM
  kill**. Native code still runs in the app process. Do not label this candidate
  as a proven fix for every process closure.
- Settings → **معلومات التشخيص** opens a report on request. It includes app and
  Android versions, device model/ABIs, process bitness, runtime profile, memory
  metadata, the last recorded model stage/error type, and Android's most recent
  available process-exit reason on API 30+. The stage is saved before entering
  native model code, so it survives a process crash.
- No microphone recordings, transcripts or progress enter the report. No
  diagnostics are uploaded automatically. The user can choose to copy it.
  Onboarding and local privacy-policy sources describe this behavior.

The Quran text/font, vocabulary, model, ayah resources, three reciters and
download behavior are preserved. No recognition feature is intentionally
disabled on ARMv7.

## Desktop model experiment (not an Android compatibility test)

ONNX Runtime 1.23.0 on Windows x86_64 CPU, two intra-op threads, separate fresh
processes. A local Yassin al-Jazaery Fatiha clip was linearly resampled to 16 kHz
and cropped/repeated to 1/3/6/1/6/3-second inputs. This is a memory/parity check,
not a word-error-rate evaluation or a meaningful ARM latency benchmark.

| Measurement | Previous options | Candidate ARMv7 options on desktop |
| --- | ---: | ---: |
| Peak process working set | 337.00 MiB | 280.93 MiB |
| Final retained working set | 337.00 MiB | 245.64 MiB |
| Final private committed memory | 456.27 MiB | 321.87 MiB |

All six outputs were finite and the corresponding logits were bit-identical.
Initial synthetic-input checks also produced identical logits. Allocation
settings can trade speed for memory: measure latency on the real Samsung;
desktop numbers do not predict ARM behavior. Raw local experiment/report:
`build/recognition_diagnostics/desktop-comparison.json` (ignored build output).

## Obtain the actual cause

1. In Play Console choose **Monitor and improve → Android vitals → Crashes and
   ANRs**. Filter to version code 9 and the reported Samsung/Android 14 profile.
   Open the issue and obtain the exception/native signal and full stack trace.
   Crash records depend on users sharing diagnostics and may be unavailable.
   [Google's instructions](https://support.google.com/googleplay/android-developer/answer/9859174).
2. If retesting the candidate, ask the tester to update through the open-test
   Play listing. Verify the installed version is 0.1.8 (10), grant microphone
   permission, and start التسميع. Test first model initialization and at least
   five minutes of continuous recitation, pause/resume and another session.
3. If the app closes again, reopen it and **before starting another session**
   open Settings → معلومات التشخيص → نسخ. Obtain that report and any available
   Play trace. A new initialization replaces the last saved stage.
4. On a connected phone, `adb logcat -b crash -d` also provides native/Java crash
   evidence. Keep microphone audio private; the diagnostic path does not need
   recorded recitation.
5. Also test an ARM64 phone. Check word detection latency, partial-page endings,
   navigation, tafsir, downloads and local playback. Native crash resolution
   and latency on the affected hardware remain release gates for production.

## Verification and packaging

The full Flutter suite passed 118 tests. After adding the memory-retry widget
test and adjusting onboarding wording, the focused memory-retry and onboarding
tests both passed (119 distinct Flutter tests verified across these runs).
Full analysis and a subsequent analysis of all changed Dart files were clean.
`:app:testDebugUnitTest` compiled the Android bridge and passed both native
input-buffer tests. These host JVM tests do not execute the Android ONNX JNI
library. AGP 9 creates unit tests for debug by default; the release unit-test
task is absent. Run host tests with Android Studio's JBR/JDK 17+.

The Arabic/English release notes contain 304/332 characters, respectively.
In-app, Markdown and both static HTML privacy sources describe local diagnostics;
the two static HTML copies are byte-identical. The website still needs deployment.
No Play or website deployment is performed by this work.

Build both ABIs together:

```powershell
C:\flutter\bin\flutter.bat build appbundle --release --target-platform android-arm,android-arm64 --no-pub
C:\flutter\bin\flutter.bat build apk --release --target-platform android-arm,android-arm64 --no-pub
python tools/verify_android_packages.py build/app/outputs/bundle/release/app-release.aab build/app/outputs/flutter-apk/app-release.apk --report build/compatibility/packages-verification-0.1.8.json
```

The verifier checks the full six-library set and 16 KB ELF load alignment per
ABI, unchanged protected asset hashes and absence of bundled MP3 audio. These
checks validate packaging, not successful recognition on a Samsung phone.

Final artifacts and verification:

- Play upload copy: `release/thabbit-0.1.8-build10.aab`, identical to
  `build/app/outputs/bundle/release/app-release.aab`.
  215,987,144 bytes; SHA-256
  `2f66adfd4c9bc955a2dc56c40ccc625cf01e07eddabee4dfcc296c27a7940e7c`.
- Universal APK: `build/app/outputs/flutter-apk/app-release.apk`.
  228,851,487 bytes; SHA-256
  `4d7375bf6e22dda3b94588abc0a7fd076d7199b56d81d90dd28dbc76e6ae9c2e`.
  Prefer updating the tester through Play: an upload-key-signed local APK may
  not update a Play-app-signing-key-signed installed app. Do not erase progress
  by recommending uninstall/reinstall as a workaround.
- Google bundletool 1.18.3 validation passed. Both manifests report
  `0.1.8` / code `10`, minimum SDK 24, target SDK 36.
- The package verifier passes for both AAB/APK: all six native libraries per
  ABI, correct ARM32/ARM64 ELF headers and dependency closure, minimum 16 KB ELF
  load alignment for every library, six unchanged protected assets, no MP3s.
- APK signature verification and `zipalign -c -P 16 4` passed. Java `JarFile`
  verifies all 393 non-signature AAB entries with one consistent signer.
  Both artifacts use the same upload certificate as build 9, SHA-256
  `3217ef9ed9de315da71b5e4541e569da8a2a936a27fed0250822b39c150f5f77`.
  Jarsigner reports the expected self-signed upload certificate and late ZIP
  manifest/JarInputStream ordering warnings; the entry-by-entry JarFile check
  verifies actual signatures and signer consistency.
- Full package metadata: `build/compatibility/packages-verification-0.1.8.json`.

**Still unverified:** successful initialization/inference and latency on the
affected Samsung; the actual cause of the build-9 closure. Keep the candidate
in open testing until those checks and any resulting correction are complete.
