# Android review update — 0.1.2 (build 4)

Production baseline supplied by the owner: **0.1.1 (build 3)**.
The pre-existing iOS project and App Store changes have been preserved.

## Delivered behavior

- Nine-page Arabic feature walkthrough on launch. Closing it leaves it enabled
  for the next launch; choosing the hide checkbox persists that preference.
  Settings can reopen it and change that preference at any time.
- Accepted Quran words retain the normal high-contrast text colour and have
  no green background or reveal animation. The current target keeps its
  separate position indicator; confirmed possible mistakes remain red.
- Android model loading, inference and greedy CTC argmax run on one background
  executor. Only frame token IDs cross the platform channel, rather than the
  full frame-by-vocabulary float matrix. The model weights are unchanged.
- Inference checks new audio every 200 ms, never overlaps requests, and consumes
  the latest pending audio as soon as a slower inference finishes. Fluent
  recitation uses up to three seconds; stalled tracking can use the complete
  six-second buffer. This is scheduling, not a promise of 200 ms device latency.
- Microphone level changes update their own widget, avoiding reader rebuilds
  about 16 times a second. Page line layouts are cached and text measurement
  objects are disposed. Phrase similarity calculations are reused per pass.
- Tracking starts at a defined position. A user can choose an ayah on the
  current page; surah and hizb navigation also anchor the selected passage.
  Earlier saved coverage is retained. An unresolved word still blocks progress.
- Interrupted Android microphone streams can recover twice automatically.
  Permission and persistent failures still display a diagnostic.
- Vibration remains enabled by default, can be disabled, and has a Settings
  test action. Mistake confirmation still requires five consistent results.
- Larger, scrollable reading with saved font size and dark mode, using the same
  source font. No alternative Mushaf edition or new Quran font was introduced.
- Bulk word-coverage resets by page range, surah range or hizb range, with
  explicit confirmation. Session history, mistakes and other coverage remain.
- Text and on-device voice search across all surahs. Matching results are
  selected explicitly because Quran phrases can occur in multiple passages.
- User-requested Warsh surah playback from the MP3Quran catalogue, with
  pause/resume/seeking. Each returned recording is checked for Warsh and surah
  availability. Playback stops on leaving the screen and pauses on interruption.
- Saadi and Ibn Kathir tafsir links open Quran.com in the browser at the start
  of the selected surah; Warsh ayah numbers are not reused as Hafs verse keys.
- Android launcher title is `ثبت`, without diacritics. Play listing metadata
  requires its own update in Play Console.

## Preservation and release notes

The bundled Magharibi Quran text, font, navigation data, vocabulary and ONNX
weights are unchanged. Recognition changes affect alignment and scheduling,
not the religious source text or global similarity thresholds.

Internet permission is used only for explicitly requested listening. There is
no network request on launch. Microphone audio, coverage and mistake history
are not sent. Both the in-app privacy policy and `docs/privacy-policy.md` have
been updated. Publish the website policy and review Play Data Safety answers
before releasing this build.

Reference contracts checked while implementing:

- MP3Quran catalogue: <https://mp3quran.org/eng/api>
- Warsh reading ID: <https://www.mp3quran.net/api/v3/riwayat>
- ONNX Java tensor API: <https://onnxruntime.ai/docs/api/java/ai/onnxruntime/OnnxTensor.html>
- Android native alignment: <https://developer.android.com/guide/practices/page-sizes>

## Device verification still required

Local verification completed: `flutter analyze --no-pub` reports no issues;
the full `flutter test --no-pub` suite passes **81 tests**; Android ARM64
release compilation succeeds. All six packaged native libraries have
16 KB-compatible ELF load-segment alignment and the APK passes `zipalign -P 16`.
The five source/model/font checksums listed in the handoff match exactly.

Verified signed ARM64 APK: `build/app/outputs/flutter-apk/app-release.apk`.
Package `com.iddigitals.quran_warsh_hifdh`, version `0.1.2`, build `4`.
APK SHA-256:
`2AEBA358D39B687275565EF9F2FB9AB4F39F15BED9A9A03F69AA7F2916025141`.

No Android device was connected during this change. The OnePlus 15 / Android 16
review is not a reproducible diagnosis. Verify installation, microphone
permission, stream recovery, real recitation latency, battery behaviour,
vibration, and online playback on that handset and a lower-end Android phone.
External catalogue availability and live audio playback also need an actual
network/device smoke test. Neither a unit test nor a successful build proves
those hardware-dependent behaviors.
