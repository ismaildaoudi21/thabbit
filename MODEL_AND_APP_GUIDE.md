# How the Warsh recognition model and app work

This guide explains the project for someone comfortable with data engineering
but new to deep learning. It separates what happens once during model training
from what happens every second inside the Flutter application.

## The shortest useful mental model

Treat the system as two related data products:

1. An offline training pipeline converts audio/text pairs into model weights.
2. A mobile serving pipeline converts live microphone samples into Arabic text,
   compares that text with the known Warsh page, and updates the UI cursor.

```mermaid
flowchart LR
  A["KFGQPC Warsh text"] --> B["Reviewed model-form text"]
  C["Warsh recitation MP3 files"] --> D["16 kHz mono waveform"]
  B --> E["Train / validation / test manifests"]
  D --> E
  E --> F["Fine-tune FastConformer with CTC loss"]
  F --> G["Export and partially quantize ONNX"]
  G --> H["Flutter app assets"]
  I["Live microphone"] --> J["Six-second rolling waveform"]
  J --> G
  G --> K["Greedy CTC transcript"]
  A --> L["Current Quran page reference"]
  K --> M["Conservative progress matcher"]
  L --> M
  M --> N["Highlight or reveal accepted words"]
```

In data-engineering language, the model weights are a compiled statistical
index. Training builds that index. Inference queries it. The page tracker is a
separate deterministic join between the noisy model result and the known Quran
reference.

## Essential deep-learning vocabulary

| Term | Meaning in this project |
| --- | --- |
| Model | A large parameterized function mapping audio samples to token scores. |
| Weight | A learned numeric parameter. The model has millions of them. |
| Training | Updating weights so correct transcripts receive higher scores. |
| Inference | Running fixed weights on new microphone audio. No learning occurs on the phone. |
| Feature | A representation of audio that is easier to learn from than raw samples. |
| Token | A vocabulary unit. Here it is usually an Arabic SentencePiece fragment. |
| Logit | An unnormalized score for one possible token at one output frame. |
| CTC blank | A special “emit nothing” class used between spoken tokens. |
| CER | Character error rate: edit operations divided by reference characters. Lower is better. |
| Epoch | One pass through the training dataset. |
| Fine-tuning | Continuing from a pretrained model instead of training random weights. |
| ONNX | A portable graph format used to run the model without PyTorch or NeMo. |
| Quantization | Storing/calculating selected weights with smaller integer values. |

## 1. The two text representations

The application must not use one string for both display and recognition.

### Display text

The visible Quran comes from the pinned KFGQPC Warsh Unicode dataset v0.10.
It keeps the exact Warsh orthography, Quranic marks, pause signs, source page
metadata, and the matching KFGQPC font. The full asset has:

- 114 surahs;
- 6,214 numbered ayahs in this Warsh/Last-Madinan counting system;
- 77,427 lexical words after excluding verse-number glyphs and standalone
  ornaments;
- a four-word unnumbered basmala sourced from KFGQPC Warsh 27:30.

The source JSON SHA-256 is
`af16278fdd34c0ef2143dd8463d31c055fd01f1b45cc500a70321bd259269a40`.
The app refuses an incompatible asset structure.

### Model-form text

An acoustic model should predict what is pronounced, not decorative Unicode
marks. A separate preliminary transformation removes combining marks and pause
symbols and maps selected Quranic small letters to explicit long-vowel letters.

For example, the display and model strings may look like this:

```text
display:    مَلِكِ يَوْمِ اِ۬لدِّينِۖ
model form: ملك يوم الدين
```

Display text is never reconstructed from the normalized model string. This is
equivalent to keeping immutable raw/source columns and separate derived feature
columns in a warehouse.

The extraction and model-form normalization still need qualified Warsh review.

## 2. Building the audio dataset

The experiment used Warsh recordings from three reciters:

- Abdul Basit for training;
- Ibrahim Al-Dosary for validation;
- Yassin Al-Jazaery for the untouched test split.

Keeping reciters disjoint is important. If the same voice appears in training
and test, the metric can measure speaker memorization rather than generalization
to a new user.

The source archives do not all use the same ayah numbering boundaries. The data
pipeline therefore does not join files to text using a naive numeric key. It
stores the reciter, original file, boundary scheme, mapped Warsh ayah or ayahs,
checksum, URL, duration, and review status on every manifest row.

The preprocessing pipeline:

1. verifies archive and audio checksums;
2. audits duration and decode behavior;
3. uses FFmpeg to decode eligible MP3 files;
4. converts them to mono, signed PCM at 16,000 samples per second;
5. joins each waveform with its candidate Warsh transcript;
6. writes speaker-disjoint NeMo JSONL manifests.

The final experimental subset contained 5,648 Abdul Basit training clips, 500
Ibrahim validation clips, and 500 Yassin test clips. Duration filters mean the
reported FastConformer validation and short-audio test evaluations use smaller
eligible subsets.

All machine-mapped rows remain `verified=false`. That is a deliberate status,
not a technical error. Low CER cannot replace listening review, recording-rights
clearance, or qualified Quran review.

## 3. Why start from a pretrained model

Training speech recognition from random weights needs much more audio and
compute. This project uses transfer learning: start with
`mohammed/fastconformer-quran-ar`, which already learned useful Quranic Arabic
acoustics, then adapt it to the Warsh corpus.

The source is an approximately 114.6-million-parameter, 18-layer
FastConformer hybrid model. It includes RNNT and CTC paths. This project trains
and exports only the encoder plus CTC head because that path is simpler and
deterministic for mobile deployment.

The source checkpoint was trained on Hafs material, so it was not shipped
unchanged. Before adaptation its validation CER on this Warsh dataset was about
72.1%. The Warsh fine-tuning step is what makes the checkpoint relevant here.

## 4. What the model does to audio

The mobile ONNX graph accepts one tensor shaped approximately as:

```text
[batch, audio_samples]
```

At 16 kHz, one second is 16,000 float samples and six seconds is 96,000.

The graph contains its own audio frontend:

1. pre-emphasis emphasizes changes between neighboring samples;
2. a Hann-window short-time Fourier transform converts waveform windows into
   frequency energy;
3. an 80-bin mel filterbank compresses frequencies using a speech-oriented
   scale;
4. logarithm converts multiplicative energy variation into a friendlier range;
5. per-feature normalization centers and scales the features;
6. the FastConformer encoder adds local convolutional and long-range contextual
   information;
7. the CTC head emits a score for every vocabulary class at every output frame.

The exported graph uses real-valued convolution kernels for the Fourier
transform so that this frontend is portable to ONNX Runtime.

## 5. CTC without the mathematics overload

Speech and text have different lengths. A two-second waveform has thousands of
audio samples but perhaps only a few words. CTC, or Connectionist Temporal
Classification, lets the model learn this alignment without manually labeling
the start and end time of every character.

CTC adds a blank class and allows repeated frame predictions. A simplified
frame path such as:

```text
م  م  blank  ل  ل  blank  ك
```

collapses to:

```text
ملك
```

During training, CTC loss sums over valid frame-level paths that produce the
reference transcript. The model is rewarded for putting probability mass on
paths that collapse to the right text.

The app uses greedy decoding: at each output frame it selects the class with
the largest score, removes CTC blanks, collapses adjacent repeated IDs, and
converts the 1,024 SentencePiece tokens back to Arabic. The blank class has ID
1,024, so the output layer has 1,025 classes in total.

Greedy decoding is fast and deterministic, but it does not search multiple
candidate sentences and does not use a language model.

## 6. How fine-tuning was performed

The first epoch trains the CTC output head and the top six encoder layers. From
the second epoch onward the full encoder is unfrozen. This staged approach lets
the new Warsh-specific output behavior adapt before smaller updates reshape the
whole acoustic representation.

Important training choices include:

- 16 kHz audio between 0.5 and 30 seconds for this FastConformer run;
- AdamW optimization;
- encoder learning rate `1e-5`;
- CTC-head learning rate `5e-5`;
- gradient accumulation and gradient clipping;
- bfloat16 mixed-precision computation;
- cosine learning-rate decay;
- validation CER after every epoch;
- saving the checkpoint with the lowest validation CER.

The best checkpoint was epoch 4 with validation CER
`0.09677778396126663` (about 9.68%).

## 7. Evaluation and what the numbers mean

The untouched short-audio test used 277 Yassin Al-Jazaery clips of at most ten
seconds:

| Artifact | Test CER |
| --- | ---: |
| Trainable NeMo checkpoint | 11.82% |
| Raw-audio FP32 ONNX graph | 11.92% |
| Partially INT8 mobile ONNX graph | 12.57% |

The critical Al-Fatihah sample produced `ملك يوم الدين` exactly and did not
substitute Hafs `مالك`.

CER is an aggregate transcription metric. It does not directly measure:

- whether every wrong tajwid event is detected;
- page-tracking false positives;
- latency or memory on a particular phone;
- correctness for a reciter unlike the three experimental voices;
- scholarly validity of the machine-mapped transcripts.

This is why the UI and documentation call the model experimental.

## 8. Exporting the model for the phone

The accepted NeMo checkpoint was wrapped with its raw-waveform frontend and
exported to ONNX opset 17 with dynamic audio length. The exporter checked the
portable frontend against NeMo before accepting the graph.

Selected matrix multiplications were dynamically quantized to signed INT8,
while convolution and the final CTC head remained in floating point. Keeping
the final head in FP32 was important: an earlier fully quantized experiment
changed the critical Warsh `ملك` prediction to Hafs `مالك` and was rejected.

Bundled artifacts:

- `model.int8.onnx`: 175,830,769 bytes, SHA-256
  `797d5706c8577dee3c877f0120ce5065b6ddf901f2245d5ca1fb09cc9df03c68`;
- `vocab.json`: SentencePiece vocabulary, SHA-256
  `1ab1e51d87ec2a2a5081a147712375b97cd3f010d4bbe2b45571d0e82fcbb93a`.

The recorded server-CPU real-time factor was approximately 0.0195 on the
277-clip test. That is not an Android benchmark; phone latency, memory, battery,
and thermal behavior still require real-device measurement.

## 9. What happens live in the Flutter app

The runtime sequence is deterministic outside the neural network:

1. The microphone captures mono PCM16 audio at 16 kHz.
2. Arbitrary plugin buffers are converted to fixed 20 ms `AudioFrame` objects.
3. Frames are converted to float values in approximately `[-1, 1]`.
4. A circular buffer keeps at most the latest six seconds.
5. Inference becomes possible after one second is available.
6. Every 25 audio frames, approximately once per half-second, the app takes a
   snapshot. It never runs overlapping inference requests.
7. ONNX Runtime runs the model locally on the CPU with two intra-operation
   threads and one inter-operation thread.
8. Greedy CTC decoding produces a plain Arabic transcript.
9. The deterministic progress tracker compares it with the current Warsh page.
10. Accepted word positions update page progress and reveal hidden words.

Audio is not uploaded or persisted. The model, vocabulary, Warsh text, and font
are all application assets, so recognition works offline.

## 10. Why the app needs a separate progress tracker

The acoustic model answers: “What text is probably present in these six
seconds?” It does not know which page is open, which word was previously
accepted, or which words should be hidden.

The progress tracker supplies that state. It:

- normalizes transcript and reference text consistently;
- folds common ASR/KFGQPC spelling differences such as hamza carriers,
  `ة/ه`, `ى/ي`, and the source's silent alif after `ى`;
- maps final connecting small wāw `ۥ` and display-marked pronominal `هِۦ`
  references (for example `إِنَّهُۥ`, `عَلَيْهِمُۥ`, and `بِهِۦ`) to
  conventional ASR spelling, while preserving `إِنَّهَا` and lexical forms
  such as `دَاوُۥدُ` and `يُحْيِۦ`;
- repairs an unambiguous missing CTC space between two adjacent page words;
- searches the complete visible page for the best one-to-ten-word phrase;
- stores accepted word indexes as a set instead of assuming one prefix;
- can establish position anywhere on the page and move back to an earlier ayah;
- gives a small continuity bonus to nearby matches without forbidding relocation;
- rejects ambiguous repeated phrases until the transcript supplies more context;
- accepts one strongly matching word immediately when it is the established
  active word or has one unambiguous occurrence on the page;
- waits for more context instead of choosing arbitrarily when that single word
  occurs in multiple eligible positions;
- gives the already established active position priority for a single-word
  retry, even when the same word (such as `فإن` or `إذا`) occurs nearby;
- requires at least 68% similarity for the complete candidate phrase;
- requires direct per-word evidence of at least 72% for every newly revealed
  word;
- requires exact agreement for one- and two-letter words because one changed
  letter is too ambiguous;
- records a likely substitution as a possible mistake only after it appears in
  five consecutive inference windows, and clears it after a correct retry;
- resets unconfirmed mismatch evidence when an intervening result disagrees,
  preventing transient decoder revisions from flashing red;
- blocks new acceptance after the mismatching position only once the mistake
  is confirmed;
- explicitly refuses Hafs `مالك` when the nearby Warsh reference is `ملك`.

The comparison layer also contains a small audited model-variant lexicon for
stable errors observed on the bundled checkpoint, including the 3:48 forms
around `الأكمه والأبرص`. These variants do not change the Quran display text
and do not lower the global similarity threshold.

### The fixed extra-word bug

The earlier matcher allowed the recognized phrase to contain one fewer word
than the reference candidate. For example, a strong match for:

```text
recognized: الحمد لله
reference:  الحمد لله رب
```

could win the fuzzy score and mark all three reference words complete. That is
why the next word could appear before it was spoken.

The matcher now:

1. compares equal-length recognized/reference word windows;
2. checks every newly revealed word independently;
3. records non-contiguous accepted indexes rather than filling an unspoken gap;
4. includes a regression test proving that `الحمد لله` does not reveal `رب`.

This intentionally favors a small delay or missed reveal over a false reveal.
The displayed raw transcript can still contain model mistakes, but those
mistakes no longer automatically become page progress.

### The strict mistake barrier

The tracker may still locate the first correctly recited phrase anywhere on
the page. After two directly matching context words expose a mismatching next
word, however, it accepts only the words before that position. Correct words
that appear later in the same ASR transcript remain unaccepted. Five
consecutive inference windows that agree on the same mismatch confirm the red
possible-mistake marker and its progress barrier; any intervening result resets
the unconfirmed evidence. A correct retry clears a confirmed mistake and allows
progress to continue. Previously accepted words elsewhere on the page are
retained.

## 11. How the page and hiding UI work

The app builds one ordered global reader from the KFGQPC page field: 608 source
page labels spanning all 114 surahs. Selecting a surah jumps to the first page
that contains it. Horizontal swiping moves through the global reader, so a
source page that contains the end of one surah and the beginning of the next is
kept intact. New-surah headings and the unnumbered basmala are inserted inside
that same page. The recognition reference is the concatenation of the page's
word arrays, and ayah markers remain visible in memorisation mode.

The Quran page consumes the available screen instead of sitting inside a
stack of selectors and navigation cards. A thin header holds the surah shortcut
and page number. A compact persistent footer holds the recognised-text status,
audio/progress indicators, hide/show action, and start/pause/resume action.
At the default font size each page is scaled down only as much as necessary to
fit the available viewport and does not scroll vertically. Pages 1–2 retain
centred composition; all later pages start from the right. If the reader raises
the font above 100% in settings, vertical scrolling is enabled. The same panel
offers dark mode.

When `إخفاء الآيات للحفظ` is active:

- unreached words keep their original layout width but become concealed blocks;
- concealed Quran words are removed from accessibility semantics;
- a word becomes visible only when its exact index has accepted evidence;
- returning to a previous ayah highlights its accepted words without erasing
  words accepted elsewhere on the page;
- a possible wrong-word position becomes a red concealed block, so the app
  signals the location without revealing the expected answer;
- reset clears accepted/error sets without changing the selected surah/page.

Four unusually long KFGQPC ayahs have a two-page source label. The app keeps
each complete ayah in one combined recitation page rather than inventing an
unreviewed word-level split. The UI is therefore mushaf-style, not a claim of
pixel-identical printed-page typesetting.

## 12. Important source files

| File | Responsibility |
| --- | --- |
| `assets/quran/warsh/warsh_quran_v10.json` | Full source-locked Warsh reference. |
| `assets/fonts/warsh.10.ttf` | Matching KFGQPC Quran display font. |
| `assets/models/warsh_ctc_mobile/model.int8.onnx` | Mobile acoustic model. |
| `assets/models/warsh_ctc_mobile/vocab.json` | CTC SentencePiece vocabulary. |
| `lib/core/audio/record_audio_capture.dart` | Platform microphone adapter. |
| `lib/core/audio/audio_frame.dart` | Deterministic 20 ms PCM framing. |
| `lib/core/recognition/rolling_audio_buffer.dart` | Six-second circular waveform buffer. |
| `lib/core/recognition/onnx_recitation_recognizer.dart` | ONNX loading, inference, and greedy decode. |
| `lib/core/recognition/ctc_vocabulary.dart` | CTC collapse and token-to-text decoding. |
| `lib/core/recognition/recitation_progress_tracker.dart` | Page-wide location, accepted-word sets, and possible-error evidence. |
| `lib/core/quran/warsh_quran.dart` | Quran asset parsing and integrity checks. |
| `lib/main.dart` | Page UI, hiding/reveal state, and runtime orchestration. |
| `research/scripts/finetune_fastconformer_warsh.py` | FastConformer fine-tuning loop. |
| `research/scripts/export_fastconformer_raw_onnx.py` | Raw-waveform ONNX export. |
| `research/src/ctc_model/full_corpus.py` | Full-corpus text/boundary mapping. |
| `research/src/ctc_alignment/aligner.py` | Offline CTC Viterbi forced aligner. |

## 13. Training versus forced alignment versus app tracking

These three concepts are easy to confuse:

- **CTC training** learns model weights from audio and transcripts.
- **Forced alignment** takes frame probabilities plus a known full reference
  and finds the best time path through that reference. The research package
  implements this offline, but it is not yet the phone's live tracker.
- **App tracking** locates rolling greedy transcripts across the visible page,
  then maintains accepted and possible-error word sets. It is cheaper and
  easier to stabilize on a phone, but less precise than a fully integrated
  streaming forced aligner.

## 14. Best next technical improvements

The most valuable next steps are:

1. Add voice activity detection so silence does not trigger unnecessary model
   calls.
2. Preserve selected logit/posterior information instead of discarding
   everything except the greedy token IDs.
3. Add acceptance hysteresis using acoustic posteriors if transient false
   reveals remain; possible wrong-word feedback already requires five
   consecutive windows.
4. Integrate a bounded streaming CTC forced alignment against the visible page.
5. Measure false reveal rate, missed reveal rate, and word latency—not only CER.
6. Benchmark memory, latency, battery, and thermal behavior on representative
   Android phones.
7. Have qualified Warsh reviewers audit the text normalization and a stratified
   sample of audio/transcript mappings.
8. Resolve recording and derived-weight redistribution rights before release.

## 15. Safety and interpretation

The system is a memorization assistant, not a religious authority. The model
can miss words, hallucinate words, or confuse acoustically similar phrases.
Every accuracy result in this document is an engineering measurement over an
experimental machine-mapped corpus. It must not be interpreted as scholarly
certification of recitation.

For an exact chronological record of datasets, checksums, rejected experiments,
metrics, RunPod work, and limitations, see `PROJECT_PROGRESS.md`.
