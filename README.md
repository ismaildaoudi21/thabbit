# ثَبِّتْ — مراجعة القرآن برواية ورش

A Flutter offline-first Quran memorisation app covering the complete Quran in the Warsh narration.

> **Research prototype and public-release status:** this is not a qualified
> Quran/tajwid authority. The repository does not yet contain a top-level code
> licence, and the current reciter-derived model must not be redistributed
> until its recording and derivative-weight rights are confirmed. Read the
> [technical report](OPEN_SOURCE_TECHNICAL_REPORT.md) and
> [third-party notices](THIRD_PARTY_NOTICES.md) before publishing a fork.

## What works

- Responsive Arabic recitation screen
- Complete 114-surah, 6,214-ayah Warsh asset sourced from KFGQPC
- Surah-only picker that jumps to the first source page containing that surah
- Edge-to-edge 608-page Mushaf reader with horizontal right/left swiping
- Direct page jump for physical Mushaf pages 1–604, plus offline navigation by
  all 60 hizbs and their thumun, rubuʿ, nisf, and three-quarter boundaries
- Compact persistent footer for recitation, hide/show, status, and progress
- Fit-to-page default typography with right-aligned ordinary pages; vertical
  scrolling is enabled only after increasing the reader font
- Light/dark reader modes and in-app font controls
- Memorisation mode that hides unreached words and reveals accepted recitation
- Offline revision plans with a selectable start/end hizb and daily test goal
- Thumun-sized memorisation tests selected from the saved hizb range, with
  automatic continuation when the passage crosses a Mushaf page
- Easy, medium, and difficult assistance levels; session results, revision
  history, streaks, weekly activity, reviewed words, and completed tests
- Selectable ayah starts with anchored tracking to prevent unintended jumps
- Strict mistake barrier: later words cannot advance until the unresolved word
  is corrected
- Repeated-evidence “possible mistake” feedback with red word-position marking
- Source-locked unnumbered basmala display, excluded before At-Tawbah
- Matching KFGQPC Warsh Unicode font bundled locally
- Real microphone capture as mono 16-bit PCM at 16 kHz
- Fixed 20 ms audio frames with input-level feedback
- Local adaptive three-to-six-second rolling-window CTC recognition with ONNX Runtime
- SentencePiece decoding and transcript-driven word progress
- Compact runtime tajwid-context analysis derived internally from the current
  KFGQPC page; no tajwid-rule label is shown in the reader UI
- Strict, boundary-scoped recognition repair for nūn idghām, iqlāb, and mīm
  idghām; unrelated boundaries remain strict
- Explicit rejection of Hafs `مالك` at the Warsh `ملك` position
- Start, pause, resume, reset, and app-lifecycle handling
- Widget and PCM framing tests
- No microphone audio persistence or upload; core reading, recitation and search work offline
- Optional, explicitly requested Warsh streaming from MP3Quran and browser links to tafsir
- Launch walkthrough with a persistent hide option and access from Settings
- Selectable recitation starts, larger reading mode and bulk coverage resets

The microphone is connected to the bundled acoustic model. Once at least one second of audio is buffered, the app attempts local inference on a 200 ms audio cadence and advances highlighting only from recognized text. A single clearly recognized word can be highlighted without waiting for a two-word phrase. Inference requests do not overlap, and only the latest six seconds of PCM remain in memory. A possible mistake is shown only after five consecutive matching observations; an intervening result resets unconfirmed evidence so temporary model revisions do not flash red.

The runtime tajwid layer is deliberately compact: it derives rule context from
the already-bundled Quran words instead of shipping the 14 MB research audit.
It safely repairs a few exact acoustic boundary forms without displaying a
rule or presenting itself as a teacher. It does **not** claim to measure madd duration, ghunnah quality,
makhraj, or every valid Warsh face; those require timestamped phoneme/acoustic
scoring and qualified reciter evaluation.

The bundled model is an experimental 114.6M-parameter Quran FastConformer adapted to the machine-mapped Warsh corpus and exported as a 175,830,769-byte partially INT8 ONNX graph. It scored 9.68% CER on the speaker-disjoint validation subset and 12.57% CER on 277 untouched Yassin Al-Jazaery clips of at most ten seconds. The critical Al-Fatihah check predicted `ملك يوم الدين` exactly. These are engineering measurements, not qualified Quran review; do not use the model as an authority for correcting recitation.

The displayed Quran text comes from the King Fahd Glorious Quran Printing Complex Warsh Unicode dataset v0.10 and is rendered with its matching font. Recognition operates on the current source page and advances continuously through its ayahs. The app-level extraction and preliminary model normalization still require review by a qualified Warsh reviewer before public release. Source URLs, versions, and checksums are recorded in the asset and in `PROJECT_PROGRESS.md`.

For a data-engineer-friendly introduction, see
[`MODEL_AND_APP_GUIDE.md`](MODEL_AND_APP_GUIDE.md). For the public technical
report—including data lineage, CTC mathematics, rejected experiments, exact
training decisions, evaluation limitations, artifact identities, and the
release checklist—see
[`OPEN_SOURCE_TECHNICAL_REPORT.md`](OPEN_SOURCE_TECHNICAL_REPORT.md).
For a course-style, end-to-end explanation with equations, implementation
details, exercises, a 12-week study plan, and verified online learning material
for every major subject, see
[`COMPLETE_MODEL_AND_ALGORITHM_COURSE.md`](COMPLETE_MODEL_AND_ALGORITHM_COURSE.md).
The source-wide investigation of Warsh نقل and fused vocative ASR risks is in
[`WARSH_PRONUNCIATION_AUDIT.md`](WARSH_PRONUNCIATION_AUDIT.md), with every
detected location in a generated JSON audit.
The corpus-wide tajwid inventory and reading guide is in
[`FULL_TAJWEED_AUDIT.md`](FULL_TAJWEED_AUDIT.md); its 57,017 overlapping
source-derived annotations are available in
`research/model_data/full_tajweed_audit.json` and remain pending qualified
Warsh review.

## Run

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

Android, iOS, and web runners are included. iOS builds require macOS and Xcode.
The ONNX runtime integration targets Android and iOS; the web runner remains a UI preview. For Android, use a 64-bit device when possible. The optimized ARM64 release APK is at `build/app/outputs/flutter-apk/app-release.apk` (188.51 MiB). It keeps the complete Quran and the partially INT8 offline model; most of the remaining size is the 175.8 MB model.

## Offline CTC research

The model-independent Phase 1 aligner lives in `research/`. It accepts saved frame-level CTC log probabilities and a known tokenized reference, then returns the best complete path with token and word boundaries. It is deliberately separate from Flutter; the live PCM frames do not become model emissions until the acoustic inference layer is added.

```sh
cd research
python -m pip install -e ".[dev]"
python -m pytest
python -m ctc_alignment --help
```

See `research/README.md` for the input schema, CLI, CTC transition rules, score semantics, and limitations.

The complete desktop acoustic-model baseline is documented in `research/MODEL_TRAINING.md`. It includes data validation, Warsh vocabulary preparation, Arabic CTC fine-tuning, held-out evaluation, emission generation, forced alignment, and ONNX export. The accepted trainable FastConformer checkpoint and reports are backed up under `research/artifacts/warsh-fastconformer-mobile-v1/`; raw training recordings remain outside the source tree.
