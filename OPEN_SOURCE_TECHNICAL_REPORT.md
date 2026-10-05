# Quran Warsh Hifdh: technical report

**Project status:** engineering research prototype  
**Application version:** `0.1.0+1`  
**Report date:** 2026-08-23  
**Intended audience:** software, data, speech-ML, and open-source contributors

> This application is not a qualified Quran, qira'at, or tajwid authority. Its
> displayed text is source-locked, but its training alignments remain
> machine-mapped and its speech decisions have not received qualified,
> word-by-word Warsh review.

## 1. Executive summary

Quran Warsh Hifdh is an offline Flutter memorisation application for the Warsh
`an Nafi` narration. It displays the complete Quran as a page-like stream of
words, records 16 kHz microphone audio, runs a Quran-specialised FastConformer
CTC model locally through ONNX Runtime, and uses a deterministic tracker to
turn the model transcript into accepted, pending, or possible-error word
states.

The important architectural decision is that these are separate systems:

1. The **display layer** renders immutable KFGQPC Warsh text and font assets.
2. The **acoustic model** converts sound into an imperfect Arabic transcript.
3. The **tracker** compares that transcript with a small region of the current
   page and applies conservative progression rules.

The model never edits the Quran text, and the Quran text is not inferred from
the model. This separation prevents an ASR hallucination or a Hafs-biased token
from silently becoming displayed scripture.

```mermaid
flowchart LR
    A["Microphone: PCM16 mono, 16 kHz"] --> B["6 s rolling audio buffer"]
    B --> C["Raw-waveform ONNX FastConformer CTC"]
    C --> D["Greedy CTC + SentencePiece decode"]
    D --> E["Arabic ASR normalisation"]
    Q["Immutable KFGQPC Warsh page words"] --> E
    E --> T["Conservative page tracker"]
    T --> U["Green accepted / red possible error / hidden pending"]
```

The selected model obtained 9.68% character error rate (CER) on a
speaker-disjoint validation subset and 12.57% CER on a short, untouched
Yassin Al-Jazaery test subset. Those numbers measure character transcription,
not tajwid, pronunciation quality, or religious correctness.

## 2. Goals and non-goals

### Goals

- Operate without a network connection after installation.
- Cover all 114 surahs using a real Warsh text source and matching font.
- Allow the reciter to begin anywhere on the current page.
- Allow a previously recited ayah or word to become accepted later.
- Never move past a credible mistake merely to keep the interface flowing.
- Keep raw microphone audio in memory only.
- Use reproducible data checks, speaker-disjoint evaluation, and artifact
  hashes.

### Non-goals

- Certifying tajwid, makharij, madd duration, or qira'at correctness.
- Replacing a qualified teacher.
- Claiming that a low aggregate CER validates every Quranic word.
- Uploading audio, analytics, or user accounts.
- Treating text from another riwayah as an acceptable substitute.

## 3. Repository map

| Path | Responsibility |
|---|---|
| `lib/` | Flutter UI, microphone service, local ONNX recogniser, and word tracker |
| `assets/quran/warsh/` | Generated full-Quran application pack and small Al-Fatihah fixture |
| `assets/fonts/` | Matching KFGQPC Warsh font |
| `assets/models/warsh_ctc_mobile/` | Current local ONNX graph and SentencePiece vocabulary |
| `test/` | Flutter unit and widget tests |
| `research/src/` | Model-independent CTC forced-alignment package |
| `research/scripts/` | Data preparation, NeMo training, evaluation, and ONNX export |
| `research/config/` | Reproducible research configuration |
| `research/model_data/` | Manifests and generated research metadata; audio is intentionally ignored |
| `MODEL_AND_APP_GUIDE.md` | Less mathematical explanation for data engineers |
| `PROJECT_PROGRESS.md` | Chronological engineering record and decisions |
| `THIRD_PARTY_NOTICES.md` | Attribution and redistribution review |

## 4. Trust boundaries and text handling

The project maintains three different representations and does not merge their
roles:

| Representation | Purpose | May change displayed scripture? |
|---|---|---:|
| KFGQPC display text | Rendering the Quran | It is the display authority |
| Preliminary model form | Tokenisation and ASR comparison | No |
| Recognised transcript | Temporary model hypothesis | No |

This distinction was introduced after the earliest handwritten seed contained
the Hafs form `مالك` in Al-Fatihah 1:4. Warsh requires the selected source form
`ملك`. The handwritten seed was quarantined, the complete source pack was
regenerated from KFGQPC material, and the tracker now explicitly rejects the
Hafs form at that Warsh position.

An available Quran MCP was also evaluated but did not expose an explicit Warsh
edition. The project rejected it as a canonical source instead of silently
using a generic Uthmani/Hafs response. The general rule is: a convenient API is
not a narration guarantee.

## 5. Quran text dataset

### 5.1 Source and pinning

The application pack was generated from the KFGQPC Warsh Unicode v0.10 data
published through the developer mirror below:

- Repository: <https://github.com/thetruetruth/quran-data-kfgqpc>
- Pinned commit: `281dbbe8eed1370daa5a023b6cd81655cbfd6473`
- Source file: `warsh/data/warshData_v10.json`
- Source SHA-256:
  `af16278fdd34c0ef2143dd8463d31c055fd01f1b45cc500a70321bd259269a40`
- Matching font: `warsh/font/warsh.10.ttf`
- Font SHA-256:
  `e6347a1b4cf0ca32e9cb187a7db8c9ecee0d5e384269ca6a943373a34ff747fb`

The generated application asset records the source URL, commit, hashes,
retrieval date, counts, normalisation status, and basmala policy inside the
JSON itself. This makes the packaged data self-describing rather than relying
only on a README.

### 5.2 Generated pack

| Property | Value |
|---|---:|
| Surahs | 114 |
| Numbered ayahs | 6,214 |
| Lexical words | 77,427 |
| Application asset size | 6,893,946 bytes |
| Application asset SHA-256 | `6f8883ee675e54a9a111623c3009e8af1d4168b04b4ac06166870be59078ad1d` |

The unnumbered four-word basmala is sourced from Quran 27:30 and placed before
surahs according to the application's display policy, excluding At-Tawbah. It
is not counted as a numbered ayah.

### 5.3 Why the font is part of the data contract

Quranic Unicode text contains specialised marks whose visual result depends on
the font. Bundling the source-matched `warsh.10.ttf` avoids substituting a
general Arabic font that may place or omit marks differently. The font hash is
therefore checked alongside the JSON hash.

## 6. Warsh recitation audio corpus

### 6.1 Sources used in the experiment

The experimental corpus was downloaded from the Warsh archive entries exposed
by EveryAyah/Alfurqan:

| Split role | Reciter | Files in archive | Archive bytes | Boundary convention used |
|---|---|---:|---:|---|
| Train | Abdul Basit Abdus-Samad | 6,214 | 1,983,091,468 | Hybrid: Last-Madinan generally, Kufi in surahs 26 and 67 |
| Validation | Ibrahim Al-Dosary | 6,236 | 2,194,175,572 | Kufi 6,236 |
| Test | Yassin Al-Jazaery | 6,237 | 667,835,522 | Kufi 6,236; extra `001000.mp3` excluded |

The use of different reciters for train, validation, and test was deliberate.
A random verse-level split would leak reciter identity, microphone/channel
characteristics, and recitation style into every split, producing an
over-optimistic evaluation.

All MP3 files passed ZIP CRC checks and the upstream `000_checksum.md5` files.
Archive integrity only proves that the downloads match the published archives;
it does not prove transcript correctness or grant redistribution rights.

### 6.2 Verse-boundary reconciliation

The number embedded in an audio filename is not universally equivalent to the
application's 6,214-ayah display numbering. Naively joining on filename would
assign some recordings to the wrong text.

The mapping was therefore generated from Quranpedia boundary primitives:

- Pinned commit: `076255281ec6f76241d7e901e27072733d02a18d`
- Generated mapping SHA-256:
  `440414dcb278f78a3afff6c6b12157d8bb983fe13871c1065c0c900ab224801b`
- Boundary-primitives SHA-256:
  `63f7bed237871b174a342d5a88688302c06929105af8dc3c3810b4e795a7e6f1`

This produced 18,686 candidate rows: 6,214 Abdul Basit, 6,236 Ibrahim
Al-Dosary, and 6,236 Yassin Al-Jazaery. Every row intentionally carries
`verified=false` and `machine_mapped_pending_qualified_review`. Machine mapping
is traceable, but it is not scholarly approval.

### 6.3 Audio audit and preprocessing

The raw audit covered 18,686 files and approximately 101.08 hours:

| Audit status | Files |
|---|---:|
| Decode error | 8 |
| Peak outside the configured range | 1,148 |
| Longer than 40 seconds | 1,500 |
| Usable-duration candidates | 16,030 |

Eligible audio was decoded with FFmpeg 6.1.1 and normalised into model-ready
16 kHz mono waveform files. The preprocessing output contained 17,029 clips
and 74.99 hours; 1,657 recordings longer than 40 seconds were excluded and
there were no conversion failures.

| Reciter | Preprocessed clips | Hours |
|---|---:|---:|
| Abdul Basit | 5,648 | 25.47 |
| Ibrahim Al-Dosary | 5,736 | 26.16 |
| Yassin Al-Jazaery | 5,645 | 23.35 |

The training experiment used all 5,648 eligible Abdul Basit clips, 500
Ibrahim clips for validation, and 500 Yassin clips for the held-out test. The
FastConformer validation loader accepted 472 clips at or below 30 seconds. A
common short-test slice of 277 Yassin clips (all at or below 10 seconds) was
fixed for export comparisons; it contains 7,088 normalised reference
characters and 0.459 hours of audio.

## 7. Model selection history

### 7.1 Desktop teacher/baseline

The first complete acoustic experiment adapted
`jonatasgrosman/wav2vec2-large-xlsr-53-arabic` at revision
`3a200094b44306af86f8732637089706f0277293`. Its output vocabulary was replaced
for the project text representation and it was fine-tuned for three epochs.

| Measurement | CER |
|---|---:|
| Best validation | 4.68% |
| Full 500-clip Yassin test | 6.03% |
| Common 277-clip short test, PyTorch | 4.01% |
| Common short test, 318.6 MB INT8 ONNX | 4.30% |

It was accurate enough to validate the pipeline but too large for the desired
mobile experience. Two smaller students were rejected rather than shipped:

- A six-layer pruned XLS-R student reached 70.13% validation CER.
- An English-pretrained Wav2Vec2-base student reached 25.33% validation CER.

This is why the project did not choose a model only because it was small.

### 7.2 Selected FastConformer

The mobile branch starts from `mohammed/fastconformer-quran-ar`, a 114.6M
parameter Quran ASR model derived from NVIDIA's Arabic FastConformer Hybrid
Large model. The source is a hybrid RNN-T/CTC network with 18 FastConformer
blocks and a 1,024-token SentencePiece vocabulary.

Its untouched, Hafs-oriented checkpoint produced 72.12% CER on the project's
Warsh validation subset. This large domain/riwayah mismatch justified Warsh
fine-tuning; it also demonstrates why a Quran model should not be assumed to be
Warsh merely because it recognises Arabic recitation.

Only the encoder and CTC branch were retained. The RNN-T prediction and joint
networks were not needed for the app's greedy CTC decoder and would complicate
mobile export.

## 8. FastConformer and CTC

### 8.1 Acoustic network

The exported graph performs the full inference path:

1. Raw float waveform at 16 kHz.
2. Pre-emphasis.
3. Hann-window short-time Fourier transform represented with `Conv1d`.
4. Power spectrum.
5. Projection to 80 mel-frequency bins.
6. Log compression with a selected `1e-7` numerical guard.
7. Per-feature mean/standard-deviation normalisation.
8. FastConformer encoder.
9. Linear CTC projection.

FastConformer combines convolutional subsampling, self-attention, feed-forward
modules, and depthwise convolution. Attention captures long-range context;
convolution is useful for local acoustic patterns; subsampling reduces the
number of time steps processed by the expensive encoder.

### 8.2 CTC objective

For audio features `X` and reference token sequence `Y`, CTC introduces a
blank symbol and sums the probability of every frame-level alignment `pi` that
collapses to `Y`:

```text
P(Y | X) = sum over pi in B^-1(Y) of product over t of P(pi_t | X)
L_CTC = -log P(Y | X)
```

`B` removes blank tokens and collapses repeated adjacent tokens. This lets the
model train from a verse transcript without word-level timestamps.

At inference time the app uses the simpler greedy approximation:

```text
best_t = argmax_k logits[t, k]
tokens = collapse_repeats(remove_blank(best))
text = SentencePieceDecode(tokens)
```

The vocabulary has 1,024 SentencePiece tokens; blank ID 1,024 creates 1,025
CTC output classes. The `▁` marker represents a learned word boundary.

Greedy CTC was selected because it is deterministic, offline, fast, and needs
no language-model service. The trade-off is lower accuracy than a tuned beam
search and language model.

## 9. Warsh fine-tuning recipe

The accepted training run used the following fixed configuration:

| Parameter | Value |
|---|---|
| Random seed | `20260822` |
| Sample rate | 16,000 Hz |
| Accepted duration | 0.5–30 seconds |
| Epochs | 4 |
| Batch size | 6 |
| Gradient accumulation | 2 |
| Effective examples per optimiser step | 12 |
| Optimiser | AdamW |
| Adam betas | `(0.9, 0.98)` |
| Weight decay | `0.001` |
| Encoder learning rate | `1e-5` |
| CTC-head learning rate | `5e-5` |
| Mixed precision | BF16 autocast |
| Gradient clipping | `1.0` |
| Schedule | Cosine decay, floor at 0.1 times initial LR |
| Selection criterion | Lowest validation CER |

Epoch 1 trained the new CTC head and top six encoder layers. Epochs 2–4
unfroze the full encoder. This staged approach lets the projection adapt first
without immediately perturbing every acoustic representation. The head used a
higher learning rate because it must learn the target token distribution from
scratch; the pretrained encoder used a lower rate to reduce catastrophic
forgetting.

The best checkpoint was epoch 4 with validation CER
`0.09677778396126663` (9.68%).

## 10. Evaluation and what the numbers mean

Character error rate is Levenshtein distance at character level:

```text
CER = (substitutions + deletions + insertions) / reference_characters
```

| Artifact | Evaluation slice | Errors / reference characters | CER |
|---|---|---:|---:|
| Best NeMo checkpoint | Speaker-disjoint validation | recorded by trainer | 9.68% |
| Best NeMo checkpoint | 277-clip short Yassin test | 838 / 7,088 | 11.82% |
| Final partially INT8 ONNX | Same 277 clips | 891 / 7,088 | 12.57% |

The critical Al-Fatihah phrase was decoded as `ملك يوم الدين`, not the Hafs
`مالك يوم الدين`, in the accepted check.

These results have important limitations:

- The validation and test speakers were not used for training, but there is
  only one primary reciter in each split.
- The headline ONNX test contains only clips at or below ten seconds.
- The 18,686 transcript mappings are machine-generated and unreviewed.
- Aggregate CER can hide serious errors on rare or short words such as `فإن`,
  `إذا`, `له`, `الأكمه`, or `الأبرص`.
- CER does not evaluate tajwid, articulation, duration, or recitation beauty.
- The source model card's reported metric is not a metric for this fine-tuned
  project and is not used as evidence here.

A public research release should add per-surah and per-word reporting,
confidence intervals, a larger multi-reciter test set, and qualified Warsh
review before making stronger claims.

## 11. ONNX export and quantisation

The raw-waveform graph was exported with ONNX opset 17 and dynamic batch/audio
length axes. Keeping feature extraction inside the graph ensures that Android
and research evaluation use the same pre-emphasis, mel filters, log guard, and
normalisation rather than two similar but drifting implementations.

The first fully quantised candidate was rejected because it changed the
critical Warsh `ملك` result to Hafs `مالك`. Model size was not allowed to
override a known narration regression.

The accepted graph uses per-channel signed INT8 weights for constant
`MatMul`/`Gemm` operations while keeping convolution and the final CTC head in
floating point. This compromise reduced the graph to 175,830,769 bytes while
preserving the critical test and limiting the common-test degradation.

The measured server CPU real-time factor was `0.0195` with eight threads:

```text
real-time factor = inference_seconds / audio_seconds
```

This means the server processed recorded audio much faster than real time. It
is not an Android benchmark; device latency, thermal throttling, RAM bandwidth,
and ONNX Runtime builds differ substantially.

## 12. Mobile inference pipeline

The app uses `record` for microphone input and `flutter_onnxruntime` for local
inference:

1. Request microphone permission.
2. Capture mono signed PCM16 at 16 kHz.
3. Split the byte stream into deterministic 20 ms frames (320 samples).
4. Convert samples to normalised `Float32` waveform values.
5. Retain only the latest six seconds in a bounded rolling buffer.
6. Begin inference after two seconds of audio.
7. Schedule a non-overlapping inference about every 50 frames, approximately
   once per second.
8. Decode the graph output greedily and send only the text to the tracker.

The ONNX Runtime session uses two intra-op threads and one inter-op thread to
avoid excessive mobile CPU contention. A new inference is not started while an
old inference is running. The design favours predictable UI responsiveness
over maximum throughput.

No microphone recording is written to storage or uploaded. The current buffer
is replaced continuously and cleared with the session lifecycle. The app does
not request network access for recognition.

## 13. Transcript-to-page tracker

The acoustic model does not decide which word tile becomes green. A separate,
testable state machine performs that task.

### 13.1 Candidate search

Each new transcript is normalised for ASR comparison and matched against
2–10-word candidates on the current page. The tracker considers the active
position first, then nearby page positions, which reduces jumps caused by
repeated words such as `فإن` and `إذا`.

The preliminary thresholds are:

- Phrase similarity: at least `0.68`.
- Per-word similarity: at least `0.72`.
- Words of two letters or fewer: exact normalised equality.

The short-word exact rule exists because a one-character difference in `له`,
`لا`, or `من` can change the word completely while still looking numerically
similar under edit distance.

### 13.2 Conservative progression

Accepted words are stored as a set of page indices rather than only a single
cursor. This enables two requested behaviours: starting at any word on the
page, and later highlighting a previously recited ayah.

After a credible mismatch at the active word, a strict one-word barrier is
created. Later transcript words cannot advance the page until that word is
corrected. The application therefore does **not** skip a mistake to maintain
momentum.

A word is marked as a possible error only after evidence repeats in two
recognition windows. This hysteresis avoids flashing red on every unstable
partial CTC transcript. Red means “the recogniser repeatedly disagreed near
this position,” not “a qualified recitation error has been proven.”

### 13.3 Normalisation policy

The comparison layer removes or reconciles selected ASR orthographic
differences, including diacritics, hamza-seat variants, standalone hamza,
`ة/ه`, `ى/ي`, and narrowly defined silent-alif forms. It also includes a small
number of documented mappings for systematic model errors, including a
specific 3:48 case and `لهو/له` behaviour. Reference construction additionally
uses immutable Uthmanic markers to omit final connecting small wāw `ۥ` and
pronominal small yā `هِۦ` from the conventional ASR reference. The checks are
position-sensitive: they preserve lexical forms such as `دَاوُۥدُ` and
`يُحْيِۦ`, and preserve the real alif in `إِنَّهَا`.

Normalisation is intentionally narrow. Broad fuzzy matching made the UI more
fluid but also accepted wrong words and skipped ahead, so it was removed. New
rules should be added only with a failing regression test and a check that they
do not accept a nearby incorrect Quranic word.

## 14. User-interface decisions

- **Surah-only selection:** the ayah dropdown was removed because the page
  itself is the recitation surface and the tracker supports starting anywhere;
  selecting a surah jumps into the global 608-page reader.
- **Full-page layout and swiping:** the Quran occupies the main viewport and
  horizontal gestures move between complete KFGQPC source pages, including
  pages that cross a surah boundary. Default text is fit to the viewport and
  right-aligned after pages 1–2; enlarged text explicitly enables scrolling.
- **Memorisation hiding:** pending words can be hidden and are revealed when
  accepted; verse markers remain visible.
- **Compact persistent footer:** recognised text, analysis state,
  possible-error message, audio level, progress, hide/show, and
  start/pause/resume stay visible while the page scrolls.
- **Reader preferences:** a minimal settings sheet controls font size, session
  reset, and a complete dark palette for Quran text, highlights, status, and
  controls.
- **Separate colours:** green is accepted evidence, red is repeated mismatch,
  gold is the current focus, and neutral placeholders are unrevealed content.
- **Lifecycle handling:** capture pauses and resumes deliberately rather than
  leaving the microphone active through app state changes.

## 15. Verification performed

The Flutter suite currently contains 24 tests covering the principal UI,
microphone framing, recognition orchestration, and word-tracker behaviours.
The research package additionally tests CTC transition and alignment logic.

High-value regression cases include:

- Warsh `ملك` remains distinct from Hafs `مالك`.
- A wrong word does not allow later words to advance.
- A reciter may begin away from the first page word.
- Previously recited positions may be accepted.
- Repeated short phrases prefer the active location.
- PCM byte chunks are converted into exact 20 ms frames.
- Inference requests do not overlap.

Tests verify software decisions; they do not replace expert Quran review or a
device benchmarking matrix.

## 16. Reproducibility and artifact identity

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| Full Quran app JSON | 6,893,946 | `6f8883ee675e54a9a111623c3009e8af1d4168b04b4ac06166870be59078ad1d` |
| Warsh font | project file | `e6347a1b4cf0ca32e9cb187a7db8c9ecee0d5e384269ca6a943373a34ff747fb` |
| Final mobile ONNX | 175,830,769 | `797d5706c8577dee3c877f0120ce5065b6ddf901f2245d5ca1fb09cc9df03c68` |
| Model vocabulary | 10,939 | `1ab1e51d87ec2a2a5081a147712375b97cd3f010d4bbe2b45571d0e82fcbb93a` |
| Accepted NeMo checkpoint | research artifact | `4bbfb0d8d6d9a95b905fa94f78ee6b68bc4475af618a25459c98460229bf813a` |

The source Quran, mapping inputs, generated mapping, model files, and
evaluation denominators are pinned or hashed. One known reproducibility gap is
that the exact Hugging Face snapshot revision of the starting FastConformer
checkpoint was not recorded during the accepted training run. A clean rerun
should pin that revision before claiming bit-for-bit reproducibility.

## 17. Open-source and redistribution status

“Source available” and “open source” are not synonyms. At the date of this
report the repository has no top-level code `LICENSE`, so recipients do not yet
have a general licence to copy, modify, or redistribute the project code.

The safest initial public release is therefore **code and methodology first**:

1. Choose and add a project code licence, for example MIT or Apache-2.0.
2. Preserve all upstream notices and model attribution.
3. Do not publish the raw reciter archives.
4. Do not publish the fine-tuned checkpoint or current ONNX graph until the
   recording and derivative-weight rights are confirmed in writing.
5. Confirm the formal KFGQPC redistribution terms for the generated text pack
   and font; if necessary, provide a reproducible fetch/build step instead of
   committing those assets.
6. Add the exact base-model snapshot revision and a machine-readable model
   card before a retrained weight release.
7. Keep the “experimental, not a tajwid authority” notice visible.

The FastConformer source model is marked CC BY 4.0 and therefore requires
attribution. EveryAyah publishes the Warsh archives and integrity checksums,
but this audit did not find a clear licence granting redistribution of the
Abdul Basit and Ibrahim Al-Dosary recordings or weights derived from them. A
separate QuranHub Yassin Al-Jazaery mirror is GPL-3.0, but that repository does
not automatically settle the provenance and rights of all experimental input
copies or of the other two reciters.

See `THIRD_PARTY_NOTICES.md` for the component-by-component review. This is an
engineering release recommendation, not legal advice.

## 18. Known risks and next research steps

Priority work before describing the application as production-ready:

1. Obtain written corpus/derivative-model permissions and complete formal
   KFGQPC terms review.
2. Have qualified Warsh reviewers audit the source extraction, boundary map,
   normalisation, and a statistically designed sample of predictions.
3. Build an error-focused evaluation set containing short/repeated words and
   the currently reported difficult cases (`فإن`, `إذا`, `له`, `الأكمه`,
   `الأبرص`).
4. Add several unseen reciters, different phones, rooms, ages, and noise
   conditions.
5. Report word error rate, per-word recall, false-accept rate, false-error
   rate, alignment latency, and bootstrap confidence intervals in addition to
   CER.
6. Benchmark latency, RAM, battery, and thermal behaviour on low-, mid-, and
   high-range Android devices.
7. Calibrate acoustic confidence or CTC prefix scores instead of treating text
   edit similarity as confidence.
8. Consider a small Quran-constrained beam decoder, while retaining an
   explicit guard against accepting a plausible but unspoken next word.
9. Pin every software/container/model version and reproduce training from a
   clean environment.

## 19. Primary references

- KFGQPC developer mirror: <https://github.com/thetruetruth/quran-data-kfgqpc>
- EveryAyah Warsh archive catalogue: <https://everyayah.com/recitations_ayat.html>
- Source FastConformer model card:
  <https://huggingface.co/mohammed/fastconformer-quran-ar>
- NVIDIA NeMo: <https://github.com/NVIDIA/NeMo>
- ONNX Runtime: <https://onnxruntime.ai/>
- QuranHub Yassin Al-Jazaery mirror:
  <https://github.com/QuranHub/quran-audio-warsh-aljazaery>

For exact commands and the chronological experiment record, continue with
`research/MODEL_TRAINING.md`, `research/README.md`, and `PROJECT_PROGRESS.md`.
