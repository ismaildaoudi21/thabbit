# Android ayah tools — 0.1.3 build 5

Production baseline supplied by the owner: **0.1.1 build 3**. This update builds
on the local **0.1.2 build 4** review fixes without changing Quran text, font,
recognition model, strict word matching, or the existing iOS project changes.

Tap any word or ayah marker, or use the new Settings entry, to open:

- Offline Tafsir al-Muyassar, bundled and loaded only on first use. Original
  commentary paragraphs remain intact. Shared passages are explained.
- Three Warsh reciters: Abdul Basit Abd al-Samad, Ibrahim al-Dosary and Yassin
  al-Jazaery. The stable reciter ID is remembered across ayahs and app restarts.
- User-controlled online audio, disabled by default. Enabling it alone does
  not contact a provider. Requests begin on play/download/catalogue actions.
- Play/pause/resume, seek within the current source clip, and repeat the whole
  selected passage. Multi-clip ayahs advance through their clips in order.
- Optional recording downloads with saved/unsaved labels and local deletion.
  Files live in Android's private, non-backed-up application directory. No
  external-storage permission is requested. Offline playback works with the
  online option disabled. No microphone audio enters the playback/cache code.

Downloads use provider catalogue MD5 checks, bounded file sizes, HTTPS, fixed
Warsh source directories, and atomic `.part` replacement. Failed or corrupt
downloads never count as saved; retry reuses already complete clips. Downloads
are explicit, with no prefetching, no bundled audio and no download-on-launch.
An initiated download may finish after closing its screen; process shutdown
can interrupt it, and the next retry replaces incomplete files.

Microphone capture pauses before opening listening. Playback stops when the
screen is closed and pauses on app interruption/audio-focus loss. Returning to
the Mushaf requires an explicit resume. Opening a hidden ayah requires a hint
confirmation; test mode disallows the full-ayah tools until the test ends.
Whole-surah MP3Quran playback remains available separately, remembers its own
catalogue reciter, and respects the same online setting.

## Numbering and source review

The 6214 displayed Warsh ayahs are mapped to the 6236 Kufi references used by
Muyassar and some recordings. Number-for-number lookup is intentionally not
used. Surahs 26/67 are handled as Abdul Basit's known source exceptions.
Where one source clip spans neighboring displayed ayahs, playback and download
require explicit acceptance of the wider passage. No artificial audio cuts or
unreviewed textual excerpts are presented as an exact ayah.

Input URLs, exact hashes, generator, source terms and the pinned MIT notice are
in `tools/sources/ayah_resources/README.md` and `tools/build_ayah_resources.py`.
Qualified textual/listening review is still required for public distribution;
automated count/checksum validation is not that review. Tanzil's Muyassar
terms permit non-commercial use; permission is required for other uses.
Streaming/downloading from EveryAyah does not establish redistribution rights.

## Privacy and publishing

The in-app policy and `docs/privacy-policy.md` describe EveryAyah, MP3Quran,
requested content/IP exposure, the preferred reciter and private downloads.
Publish that updated policy to appthabbit.com and reassess Google Play Data
Safety against provider practices before releasing this version. The website
and Play Console were not changed by this implementation.

## Validation

`flutter analyze --no-pub` passes with no issues; `flutter test --no-pub`
passes all **93 tests**. These include complete mapping coverage, Fatiha and
the surah 26/67 exceptions, preferences after reopening, cached playback with
online audio disabled, failed downloads, deletion, explicit wider-context
acceptance, repeat, interruption, reader word/marker taps, and hidden-ayah
confirmation with microphone pause. Three live sample clips (one per reciter)
match the pinned provider checksums. All five existing Quran/navigation/font/
model/vocabulary source hashes are unchanged.

Widget tests use a method-channel fake; they do not establish real-device playback,
Android audio-focus behavior, or aircraft-mode behavior on physical hardware.
Device checks should cover download → disable network → replay, reciter
persistence after restart, interruptions, low storage, source 404s, and shared
verse-boundary passages, especially Fatiha, Shuara and Mulk.

Final Android build verification (2026-11-08):

- Signed arm64 release APK: `build/app/outputs/flutter-apk/app-release.apk`.
- Application ID `com.iddigitals.quran_warsh_hifdh`; version name `0.1.3`, code `5`.
- 199,548,734 bytes; SHA-256
  `9a83a93b291abf5233ccc21a456a98620b24ad8523ef6b462dd519407ed46ae0`.
- `apksigner verify --verbose` succeeds, APK Signature Scheme v2.
- `zipalign -c -P 16 4` succeeds; all six ELF libraries have load alignment
  of at least 16 KB.
- Packaged tafsir/audio resource and all five protected existing assets match
  their on-disk verified SHA-256 values. Resource generation is deterministic:
  `fe4bd2cb3836b9e7a399b1d56d86eda236d1d0a6b3d11beb39ca557664804053`.

The build still emits the existing upstream Kotlin-plugin migration warning
for flutter_onnxruntime. It does not prevent this build.
