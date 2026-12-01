# Android 0.1.4 build 6 — whole-surah downloads and passage listening

This supersedes the listening/search behavior in `ANDROID_AYAH_TOOLS.md`.
Production baseline remains the owner's confirmed **0.1.1 build 3**.

## User-visible changes

- Audio is optional and stays outside the app package. Each download button
  downloads the **entire current surah** for the selected reciter, independently
  of the chosen listening range. The briefly explored bundled full-Quran audio
  was withdrawn at the owner's request and is not included in Android assets.
- All three Warsh reciters remain: Abdul Basit, Ibrahim al-Dosary and Yassin
  al-Jazaery. The same stable preference key preserves existing choices.
- After download, play a selected inclusive **from ayah / to ayah** passage,
  the current ayah, or all the surah. Repeat loops the complete selected
  passage, not just its last clip. Changing the range stops the old passage.
- Playback uses local files only. There is no streaming, internet switch,
  remotely loaded reciter catalogue, MP3Quran integration or external tafsir
  browser route. The INTERNET permission remains solely for explicit downloads.
- Download progress, cancellation, retry, partial-download labels and deletion
  are available in the listening tab. Deletion affects only this surah/reciter.
  Existing complete individual clips remain compatible with the cache, although
  playback is enabled only when the selected reciter's whole surah is complete.
- Tafsir and listening have separate tabs, a readable ayah card with previous/
  next navigation, adjustable tafsir size, range shortcuts and an audio mini
  control while reading tafsir. Long ayahs and controls scroll on small phones.
- Open these tools by tapping a word or ayah marker in the Mushaf. Their Settings
  entries have been removed. Hidden-ayah hint confirmation and challenge help
  restrictions remain in place. Returning to the Mushaf does not restart capture.
- Quran search is **typed text only**; its screen has no audio capture or model
  dependency. Recitation recognition itself retains its microphone functionality.
- Onboarding now explains these flows. Both the in-app and website-source
  privacy policies describe download-only network use and typed-only search.

## Implementation and boundary integrity

Whole-surah ZIPs come directly from the existing pinned reciter directories:
`https://everyayah.com/data/warsh/<reciter-directory>/zips/SSS.zip`.
All three Fatiha ZIP endpoints were checked. No full-Quran archive is requested
by the app. Only the chosen surah is downloaded, with no background prefetch.

The native layer enforces known reciters, numeric filenames, same-surah,
consecutive complete download manifests, unique entries, bounded file/total
sizes, and MD5 checks against the bundled catalogue. It writes `.part` files
and atomically promotes only complete verified clips. ZIP entry paths are
never used as extraction destinations. Source license metadata and the optional
unnumbered `001000.mp3` are not treated as numbered clips. Missing or corrupt
files prevent the surah from being labeled ready. Playback never falls back
to a URL if a local recording is absent or invalid.

One explicit download can continue after its screen closes while the app
process remains alive. Process shutdown may interrupt it; partial complete
files can be deleted or the surah download retried. This is not a background
service and does not promise completion after Android stops the process.

Passage plans use displayed Last-Madinan numbering, deduplicate shared Kufi
clips and retain source order. Wider-context consent is required only for
source content **outside** the selected displayed range. For a full Kufi
Fatiha, the numbered source basmala is included. Abdul Basit's known surah
26/67 exceptions remain mapped explicitly. Qualified listening/text review
still matters; counts and hashes alone do not certify religious correctness.

Source-attribution and upstream terms in `THIRD_PARTY_NOTICES.md` and
`tools/sources/ayah_resources/README.md` remain applicable. Downloading files
does not establish a new redistribution license. The provider archives include
`000_license.html`, which points to the provider's license website.

## Release checks

The full suite passes **98 tests**. The 15 feature tests also pass after the
final progress-label change. They cover all 114 full-surah manifests for every
reciter, range ordering/deduplication, source-boundary exceptions, saved reciter
choice, whole-surah download/reopen, offline-only playback, repeat, cancellation,
retry, deletion ownership, interruption, typed search and a narrow phone layout.
Analysis passes with no issues. Rendered previews are under `build/previews/`.

Live Fatiha ZIPs for all three reciters pass the pinned clip checksums.
Al-Baqarah archive metadata was inspected directly: Abdul Basit has 285 source
clips / 161,180,453 bytes; Ibrahim has 286 / 167,767,646 bytes; Yassin has
286 / 62,722,575 bytes. The download bound accommodates these larger surahs
(256 MiB per archive's extracted audio, 32 MiB per clip), rather than rejecting
legitimate long recitations. All expected source filenames are present.

Final signed-APK evidence is recorded below after verification. Physical-device
checks should include each reciter, a long surah, connection loss/cancellation,
low storage, restart and offline replay, range limits, repeat across a multi-clip
passage, audio-focus interruption, and source-boundary examples in Fatiha,
Shuara and Mulk. The website privacy source is updated locally; deployment and
Play Console/Data Safety edits have not been performed.

Final package verification (2026-11-08):

- Signed arm64 APK: `build/app/outputs/flutter-apk/app-release.apk`.
- Package `com.iddigitals.quran_warsh_hifdh`, version `0.1.4`, build `6`.
- 199,532,550 bytes; SHA-256
  `677e86c5b7c50661d5c5e3b2925273af54e726f659057bba3b70225b5f03eb0a`.
- APK Signature Scheme v2 verification and `zipalign -c -P 16 4` both pass.
- All six native ELF libraries have load alignment of at least 16 KB.
- No MP3 recordings are packaged. All six packaged Quran/model/font/resource
  hashes match the verified local assets; all five protected existing asset
  hashes remain unchanged.
- No Android device is attached, so the device checks above remain outstanding.
  The existing flutter_onnxruntime Kotlin migration warning remains non-blocking.
