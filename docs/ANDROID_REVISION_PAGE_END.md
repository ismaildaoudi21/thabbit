# Android 0.1.6 build 8 — advance from partially recited pages

The owner reported that reaching the end of a page could leave normal
revision stuck because earlier words on that page had not been recited.
The previous navigation rule required every word to be accepted.

## Behavior

- Normal revision now advances when the current page ending is recognized.
  Earlier unrecited words no longer prevent that page turn. Capture remains
  running across the transition, and recognition starts on the new page.
- Only words actually recognized are added to saved coverage. Skipped words
  remain unrevised. The page attempt is recorded as incomplete unless its
  full word coverage has been accepted.
- At page 604, reaching the ending pauses capture and shows an end-of-Mushaf
  message. A partial final-page attempt remains incomplete in history.
- Saved coverage alone never turns a page: the ending must be heard during
  the current recognition update. Audio from the previous page is discarded
  during the page change.
- Memorization challenges retain their existing complete-range requirement.
  The walkthrough describes automatic advancement from a partial page.

## Recognition evidence

Normal word/cursor tracking runs first. If an unresolved earlier word blocks
the ending, regular revision can independently locate an exact normalized
ending phrase of at least three words. A phrase repeated earlier on the same
page needs longer context to locate the ending unambiguously. A lone common
final word cannot jump over an unresolved passage; a final word recognized
at the active cursor is sufficient as before.

The fallback accepts only the observed ending words and leaves earlier gaps
and confirmed mistakes intact. It is enabled per tracking call only during
regular revision. The ordinary strict tracker remains the default for other
callers, including memorization challenges.

No Quran text, fonts, recognition model, listening/download behavior, network
permissions or privacy behavior changed. Existing iOS/store changes are
preserved. Production remains the owner's confirmed 0.1.1 build 3; this is a
local Android follow-on build, not a published release.

## Verification

Regression checks cover a page-4-to-page-5 turn with gaps, retained microphone
capture, accurate partial coverage/history, stale prior-page audio, final-page
handling, fully recited pages, unresolved mistakes, ambiguous/incorrect ending
phrases, saved ending words, and a selected final-word cursor. Widget fixtures
preload Quran asset futures outside individual test fake-async zones.

The full suite passes **114 tests**, and static analysis reports no issues.
Signed package verification (2026-11-08):

- Arm64 APK: `build/app/outputs/flutter-apk/app-release.apk`.
- Package `com.iddigitals.quran_warsh_hifdh`, version `0.1.6`, build `8`.
- 199,598,218 bytes; SHA-256
  `3c129a1a0ad52d21949f05f2ce894568402c840493b5aac4147bf77765c529b2`.
- APK Signature Scheme v2 and `zipalign -c -P 16 4` pass.
- All six native ELF libraries have load alignment of at least 16 KB.
- All six protected packaged Quran/navigation/font/model/resource hashes
  match their unchanged verified source files. No MP3 audio is bundled.

Real-device microphone recognition and automatic page-turn timing remain to
be checked on Android hardware.
