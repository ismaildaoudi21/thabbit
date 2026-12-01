# Android 0.1.5 build 7 — Mushaf during recitation playback

**Listening swipe correction, 2026-11-14 (included in 0.1.11+13):** the owner
confirmed the updated app is installed, the arrows work, and swiping fails;
screenshots show fractional page positions around pages 81–83 during a
single-ayah Yassin passage. The earlier full-width swipe test did not cover
short, slow gestures or an ayah-status update arriving during a drag.
Both new regressions fail before the correction: a 72 dp slow left swipe
returns to page 82, and a playback update interrupts a rightward drag.

Listening now handles physical horizontal swipes as a bounded one-page
command on release: left advances, right returns. A 48 dp movement (or a
shorter 18 dp flick at 400 dp/s) commits one whole page through the same
browsing method as the arrows. The underlying PageView cannot be dragged to
a fractional position; its order is explicitly LTR, and Arabic page content
remains RTL. Following is suspended during a recognized horizontal gesture.
An incomplete or cancelled gesture restores following if it was previously
enabled; completed browsing retains the existing follow-recitation behavior.
The seek slider remains outside the page gesture region. The walkthrough
now explains whole-page turns on release.

All nine focused listening checks pass, including the actual HifdhApp
playback route with the original Mushaf renderer and 72 dp swipes, slow
gestures in both directions, playback interruption, pointer cancellation,
the seek slider, page limits and existing playback controls. Full-suite,
analysis and release-package verification pass: 130 Flutter tests, clean
analysis, validated bundle/manifest/signature, both ARM ABIs and all six
protected assets. The signed artifact is
`release/thabbit-0.1.11-build13.aab`; see `ANDROID_RELEASE_0_1_11.md`.
These tests cover the reproduced cases; direct
retesting on the owner's phone remains to be done.

**Listening swipe report, 2026-11-14:** the owner reports that listening still
advances with a left-to-right swipe. A regression added to the actual
`HifdhApp` playback-route test, using the supplied original Mushaf renderer
on a 320×640 viewport, passes: a physical right-to-left drag advances page
1 → 2, and a left-to-right drag returns 2 → 1. The existing code and build-12
artifact have not been changed by this investigation. The installed version
has been requested; no Android device is connected for direct reproduction.
Evidence: `build/listening-direction-integration.log` (one focused test passed).
This automated result does not resolve the reported phone behavior.

**Current navigation follow-up, 2026-11-14 (included in 0.1.10+12):** the owner has
reversed the original arrow preference described in this build-7 snapshot.
The left arrow now advances and the right arrow goes back in tafsir/ayah
tools and Mushaf listening. Quick left swipes on the ayah card or tafsir
text advance the ayah; right swipes return. Long-press text selection and
copy remain available, and mouse text selection is not navigation. The
listening settings form keeps its controls; Mushaf page swipes advance to
the left and return to the right. Navigation is bounded by the surah's first/
last ayah and Mushaf pages 1/604. Manual browsing and return-to-recitation
behavior remain unchanged. Onboarding reflects the new directions.

Navigation verification: all 127 Flutter tests pass and static analysis of
`lib`/`test` is clean. The navigation checks cover arrow placement, swipes in
both ayah-tool tabs and the tafsir text, held text selection, first/last ayah
limits, listening pages 1/604, manual browsing and playback following. Logs:
`build/android-followup-full-tests.log` and
`build/android-followup-analysis.log`. The verified AAB is
`release/thabbit-0.1.10-build12.aab`; see `ANDROID_RELEASE_0_1_10.md`.
No Play release was published by this work; build-11 artifacts do not include
this follow-up. The original build-7 results below are historical.

Production baseline remains the owner's confirmed **0.1.1 build 3**.
This follows `ANDROID_SURAH_DOWNLOADS.md`; all three reciters, optional
whole-surah downloads and local passage playback remain available.

## Behavior

- Starting a downloaded passage opens the full Quran page in the existing
  fixed Mushaf layout, using the original Warsh font and text. The current
  ayah receives a light gold background with normal readable text.
- The highlight follows the active local recording and automatically turns
  to its page. Repeating the passage returns to its first ayah and page.
- Page arrows and swiping allow browsing during playback. Browsing away
  suspends automatic page following; **متابعة التلاوة** returns to the active
  ayah. Pause/resume, repeat and seeking remain below the page.
- The tafsir button stops playback and returns to commentary for the current
  ayah. Closing or Android Back also stops playback. Capture stays paused;
  listening does not count as memorization/revision progress.
- Build 7 originally used the right arrow to advance and the left to return;
  the 2026-11-14 follow-up above supersedes that direction.
- The walkthrough describes page highlighting, following and arrow direction.
  There are no new permissions or network operations; the existing in-app
  and website-source privacy policies still describe the current behavior.

## Mapping and performance

The source audio status supplies a zero-based clip index. Passage plans now
retain each clip's complete displayed Warsh ayah coverage. When a source
recording spans two displayed ayahs, both are highlighted with an explicit
notice. There is no invented within-recording timing. A Kufi full-Fatiha
basmala highlights only the unnumbered basmala, separately from the first
numbered Warsh ayah. Existing wider-context consent still applies.

The screen polls native status every 200 ms with at most one request in
flight. Position updates rebuild the playback controls only; the Quran page
rebuilds on ayah/page changes. The screen stays awake during playback and
releases that request on pause, lifecycle interruption and exit. Microphone
recognition performance and accepted-word styling are unchanged.

The main reader supplies its existing Mushaf renderer to the listening route.
The route also has a full-page fallback renderer for independent use/testing.
Original Quran/navigation/font/model assets and mapping data are unchanged.

## Verification

Feature checks include all reciter/surah manifests, clip coverage, shared
boundaries and basmala, page transitions and repeat, manual browsing/follow,
pause/resume, tafsir return, Android Back, tafsir arrow direction/limits, and
the production Mushaf renderer on a 320 × 640 logical-pixel screen. The latter
also verifies that playback leaves microphone capture paused and progress
unchanged. Rendered production-layout previews are available locally in
`build/previews/mushaf-listening-fatiha.png` and
`build/previews/mushaf-listening-baqarah.png`.

The full suite passes **107 tests**. Static analysis passes with no issues.
The production-layout screenshot harness also passes.

Final package verification (2026-11-08):

- Signed arm64 APK: `build/app/outputs/flutter-apk/app-release.apk`.
- Package `com.iddigitals.quran_warsh_hifdh`, version `0.1.5`, build `7`.
- 199,598,218 bytes; SHA-256
  `54b36d3903c777a6825370dabe3fa93ce8454cda56c11425ccd67ecc8af8af2c`.
- APK Signature Scheme v2 verification and `zipalign -c -P 16 4` pass.
- All six native ELF libraries have load alignment of at least 16 KB.
- All six packaged Quran/navigation/font/model/resource hashes match their
  verified unchanged sources. No MP3 recordings are bundled.

No physical Android device is attached. Real-device audio synchronization,
focus interruption, screen wake behavior, long passages and rotation should
still be checked before publishing. This update has not been published.
