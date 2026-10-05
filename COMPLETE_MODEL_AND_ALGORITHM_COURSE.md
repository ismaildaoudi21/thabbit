# Quran Warsh Hifdh: complete model, algorithm, data, and learning guide

**Audience:** data engineers, software engineers, ML beginners, reviewers, and
open-source contributors  
**Project snapshot:** 2026-08-23  
**Purpose:** explain what was built, why each major decision was made, what was
actually trained, how the mobile app works, what remains experimental, and what
to study to understand or improve every part of the system.

> This is an engineering and learning document, not a Quranic or tajwid ruling.
> The application and its model are experimental. A qualified Warsh reviewer
> must validate the text-to-recitation mappings and evaluation protocol before
> the system can be presented as an authority on recitation.

## How to use this document

There are three useful reading paths:

1. **Understand the product:** read sections 1, 2, 12, 13, and 18.
2. **Understand the model:** read sections 3 through 11.
3. **Reproduce or improve it:** read sections 4 through 17, then follow the
   12-week course plan in section 20.

Every major subject ends with learning material and a practical exercise. The
links favor primary papers, official framework documentation, and free course
material. They were checked on 2026-08-23.

---

## 1. Executive summary

The project contains two connected systems:

1. An **offline ML pipeline** that converts paired Warsh recitation audio and
   normalized Quran text into a FastConformer CTC acoustic model.
2. An **offline mobile serving pipeline** that records the user, recognizes a
   rolling six-second window, compares the noisy transcript with the known
   Warsh page, and updates word highlights.

The neural network does not directly color Quran words. It returns text. A
separate deterministic algorithm decides where that text belongs on the page,
which words have enough evidence, and whether progress must stop at a possible
mistake.

```mermaid
flowchart LR
    A["KFGQPC Warsh display text"] --> B["Model-form reference"]
    C["Warsh MP3 recordings"] --> D["16 kHz mono waveforms"]
    B --> E["Speaker-disjoint manifests"]
    D --> E
    E --> F["Fine-tune FastConformer CTC"]
    F --> G["Validate NeMo checkpoint"]
    G --> H["Raw-waveform ONNX export"]
    H --> I["Selective INT8 quantization"]
    I --> J["Flutter app assets"]
    K["Live microphone"] --> L["6 s rolling PCM window"]
    L --> J
    J --> M["Greedy CTC transcript"]
    A --> N["Current page reference"]
    M --> O["Conservative page tracker"]
    N --> O
    O --> P["Accepted/error/focus word states"]
```

### What is currently true

- The app contains all 114 surahs, 6,214 numbered ayahs, and 77,427 lexical
  words from the pinned KFGQPC Warsh source.
- The selected model has approximately 114.6 million parameters and 18
  FastConformer blocks.
- It started from `mohammed/fastconformer-quran-ar`, then was fine-tuned on the
  experimental Warsh corpus.
- The accepted run trained on 5,648 eligible Abdul Basit clips. It selected
  checkpoints using a speaker-disjoint Ibrahim Al-Dosary validation set and
  evaluated the final artifact on an untouched Yassin Al-Jazaery test set.
- The best checkpoint reached 9.68% validation CER. The selectively quantized
  mobile ONNX model reached 12.57% CER on a fixed 277-clip short test.
- The app runs inference locally. It uploads and stores no microphone audio.
- The app can locate a multi-word phrase anywhere on the visible page, return
  to an earlier ayah, and stop at a credible unresolved mismatch.

### What is not currently true

- It is not trained on a diverse population of ordinary users.
- It has only one primary reciter in each train/validation/test role.
- The 18,686 audio-to-text mappings are machine-generated and still marked
  unverified pending qualified listening review.
- It does not calculate makhraj, tajwid-rule correctness, or madd duration from
  phoneme boundaries.
- A green word means the ASR and tracker found enough textual evidence; it does
  not mean a scholar certified the pronunciation.
- A red word means repeated local disagreement; it is a possible mistake, not
  a definitive religious judgment.
- The current reciter recording rights and derivative-weight rights have not
  been fully cleared for public redistribution.

This distinction is fundamental. “The whole Quran is present” describes text
coverage. “The model is trained on full-Quran recordings” describes the source
coverage of one training reciter after duration filtering. Neither statement
means robust performance for every voice, phone, room, accent, age, or tajwid
phenomenon.

### Learning material

- [Google Machine Learning Crash Course](https://developers.google.com/machine-learning/crash-course/): practical ML fundamentals.
- [Dive into Deep Learning](https://d2l.ai/): an executable book covering the mathematics, neural networks, optimization, and generalization.
- [Stanford CS224S: Spoken Language Processing](https://web.stanford.edu/class/cs224s/index.html): a speech-recognition-oriented university course.

### Exercise

Explain the system to another engineer using only these three nouns:
**recognizer**, **reference**, and **tracker**. If the tracker and recognizer
become one concept in the explanation, reread this section.

---

## 2. Repository architecture and source of truth

The project deliberately separates Quran data, acoustic recognition, tracking,
audio capture, UI, and research code.

| Path | Responsibility |
|---|---|
| `assets/quran/warsh/warsh_quran_v10.json` | Immutable full Warsh display pack plus derived model-form words |
| `assets/fonts/warsh.10.ttf` | Source-matched KFGQPC Warsh rendering font |
| `assets/models/warsh_ctc_mobile/model.int8.onnx` | Shipped offline acoustic model |
| `assets/models/warsh_ctc_mobile/vocab.json` | SentencePiece tokens and CTC blank metadata |
| `lib/core/audio/` | Microphone capture, PCM parsing, 20 ms framing, RMS level |
| `lib/core/recognition/onnx_recitation_recognizer.dart` | ONNX session and greedy CTC decoding |
| `lib/core/recognition/rolling_audio_buffer.dart` | Bounded six-second waveform history |
| `lib/core/recognition/recitation_progress_tracker.dart` | Transcript-to-page matching and mistake barrier |
| `lib/core/quran/warsh_quran.dart` | Quran pack validation and recognition reference construction |
| `lib/main.dart` | Reader UI and orchestration |
| `research/scripts/` | FastConformer manifest, training, evaluation, export, and audits |
| `research/src/ctc_alignment/` | Model-independent CTC Viterbi forced alignment |
| `research/artifacts/warsh-fastconformer-mobile-v1/` | Accepted checkpoint and evaluation reports |
| `test/` and `research/tests/` | Mobile logic/UI and research algorithm regressions |

### Architectural decision

The app uses immutable source data and derived fields instead of mutating the
Quran string until it resembles ASR output. This is the same principle a data
engineer uses when preserving a raw bronze table and creating reviewed silver
features downstream.

```text
display string     = source authority used for rendering
model-form string  = training target derived from pronunciation assumptions
recognition string = narrow comparison form used by the page tracker
```

Never reconstruct display text from the model or recognition form.

### Learning material

- [Flutter app architecture guide](https://docs.flutter.dev/app-architecture/guide/): official separation-of-concerns guidance.
- [Flutter architecture concepts](https://docs.flutter.dev/app-architecture/concepts): layers, state, and testability.

### Exercise

Trace one word from its JSON row through `QuranWord`, the page tracker, and the
word chip. Write down which representation is used at each boundary.

---

## 3. Deep-learning foundations for a data engineer

### 3.1 A model is a parameterized function

The acoustic model implements a function:

```text
f_theta(waveform) -> frame-by-frame token scores
```

`theta` is the set of roughly 114.6 million learned parameters. Training
changes `theta`; inference does not.

At each optimizer step:

1. A batch of waveforms and transcripts enters the model.
2. The forward pass produces token log probabilities.
3. CTC loss measures how much probability the model assigned to valid paths
   that collapse to the transcript.
4. Backpropagation computes the gradient of loss with respect to trainable
   parameters.
5. AdamW updates those parameters.

The phone only performs step 2 and decoding. There is no on-device learning.

### 3.2 Parameters, hyperparameters, and state

| Concept | Example in this project |
|---|---|
| Learned parameter | Attention projection matrix values |
| Hyperparameter | Encoder learning rate `1e-5` |
| Training state | AdamW momentum estimates |
| Artifact | `best.nemo` or `model.int8.onnx` |
| Feature | 80-bin log-mel values |
| Label | SentencePiece token sequence |
| Metric | Character error rate |

The optimizer state is useful while training but not needed for mobile
inference. ONNX contains the inference graph and fixed weights, not the
training loop.

### 3.3 Generalization

Low training loss only shows that the model fits examples it saw. The goal is
generalization to unseen speakers and conditions. This is why reciters are
split by identity instead of randomly splitting ayahs from all voices.

### Learning material

- [Google ML Crash Course modules](https://developers.google.com/machine-learning/crash-course/): loss, gradient descent, neural networks, overfitting, and production ML.
- [Dive into Deep Learning, linear neural networks](https://d2l.ai/chapter_linear-regression/index.html).
- [Dive into Deep Learning, optimization](https://d2l.ai/chapter_optimization/index.html).

### Exercise

Open `research/artifacts/warsh-fastconformer-mobile-v1/metrics.jsonl`. Plot
training loss and validation CER by epoch. Explain why they are related but not
interchangeable.

---

## 4. Quran text data and normalization

### 4.1 Display source

The app pack comes from KFGQPC Warsh Unicode v0.10 through the developer mirror:

- Repository: <https://github.com/thetruetruth/quran-data-kfgqpc>
- Pinned commit: `281dbbe8eed1370daa5a023b6cd81655cbfd6473`
- Source file: `warsh/data/warshData_v10.json`
- Source SHA-256:
  `af16278fdd34c0ef2143dd8463d31c055fd01f1b45cc500a70321bd259269a40`
- Matching font SHA-256:
  `e6347a1b4cf0ca32e9cb187a7db8c9ecee0d5e384269ca6a943373a34ff747fb`

The generated pack has:

| Property | Value |
|---|---:|
| Surahs | 114 |
| Numbered ayahs | 6,214 |
| Lexical words | 77,427 |
| JSON bytes | 6,893,946 |
| JSON SHA-256 | `6f8883ee675e54a9a111623c3009e8af1d4168b04b4ac06166870be59078ad1d` |

The four-word unnumbered basmala is sourced from 27:30. It is displayed before
surahs according to the project policy and excluded before At-Tawbah.

### 4.2 Why Unicode and font are one contract

Quranic combining marks and special code points are not guaranteed to render
correctly with an arbitrary Arabic font. The matching font is therefore part
of data correctness, not cosmetic styling.

### 4.3 Model-form normalization

An acoustic model should predict spoken content, not every ornamental Unicode
mark. The generated asset therefore stores both:

```text
display:    مَلِكِ يَوْمِ اِ۬لدِّينِ
model form: ملك يوم الدين
```

The transformation removes selected diacritics and pause marks, reconciles
Quranic small letters, and produces the spelling expected by the training
tokenizer. This policy is preliminary and requires qualified Warsh review.

### 4.4 Recognition-form normalization

The tracker performs an additional narrow comparison transformation:

- removes Arabic combining marks and tatweel;
- folds hamza seats into a common alif/letter representation;
- reconciles `ة/ه` and `ى/ي` for noisy ASR comparison;
- removes a narrowly defined silent orthographic alif after alif maqsura;
- preserves the source display string;
- handles only documented model/source differences with tests.

Recent corpus-wide rules use the immutable display marker to distinguish a
connecting small letter from a real lexical letter:

| Display | Generated form before comparison | Tracker reference |
|---|---|---|
| `إِنَّهُۥ` | `انهو` | `انه` |
| `عَلَيْهِمُۥ` | `عليهمو` | `عليهم` |
| `بِهِۦ` | `بهي` | `به` |
| `إِنَّهَا` | `انها` | `انها` (unchanged) |
| `دَاوُۥدُ` | lexical form | preserved |
| `يُحْيِۦ` | lexical form | preserved |

The audit found 2,142 words containing small waw U+06E5. The position-sensitive
rule changes 2,114 final connecting cases and preserves 28 lexical/internal
cases. It also found 934 pronominal small-ya U+06E6 cases.

These are comparison fixes, not neural-network fine-tuning. The model weights
did not change when these rules were added.

### 4.5 Why broad fuzzy normalization was rejected

A broad equivalence table makes the interface look smooth but can turn a wrong
word into a match. In a memorization app, a false acceptance is often more
harmful than asking the user to repeat a correct word. Every new equivalence
should therefore include:

1. a captured model output;
2. the exact Quran position;
3. an explanation of the Warsh/orthographic behavior;
4. a positive regression test;
5. a negative test showing a nearby wrong word is still rejected.

### Learning material

- [Unicode Arabic chart](https://www.unicode.org/charts/PDF/U0600.pdf): primary code-point reference.
- [SentencePiece repository](https://github.com/google/sentencepiece): explains Unicode-first subword tokenization and the `▁` boundary marker.
- The local [WARSH_PRONUNCIATION_AUDIT.md](WARSH_PRONUNCIATION_AUDIT.md) records project-specific pronunciation risks.

### Exercise

Pick ten display words containing Quranic small letters. For each word, record
the Unicode code points, display text, model form, recognition form, and whether
the transformation changes an actually pronounced lexical letter.

---

## 5. Audio corpus: provenance, exploration, and splitting

### 5.1 Experimental sources

The experiment used the Warsh archives exposed by EveryAyah/Alfurqan:

| Role | Reciter | Catalog files | Boundary convention |
|---|---|---:|---|
| Train | Abdul Basit Abdus-Samad | 6,214 | Hybrid Last-Madinan/Kufi mapping |
| Validation | Ibrahim Al-Dosary | 6,236 | Kufi |
| Test | Yassin Al-Jazaery | 6,237 | Kufi; extra `001000.mp3` excluded |

Archive sizes were approximately 1.98 GB, 2.19 GB, and 0.67 GB respectively.
Checksum validation proved file integrity, not transcript validity or license.

### 5.2 Why filename is not the join key

The app text uses a 6,214-ayah counting/boundary system while two audio
archives use 6,236 Kufi boundaries. A filename such as `026001.mp3` is not by
itself a safe semantic key. The project generated traceable mappings from
Quranpedia boundary primitives and pinned their hashes.

The resulting audit manifest contains 18,686 candidate rows:

- 6,214 Abdul Basit rows;
- 6,236 Ibrahim Al-Dosary rows;
- 6,236 Yassin Al-Jazaery rows.

Every candidate remains `verified=false` and
`machine_mapped_pending_qualified_review`.

### 5.3 Audit and preprocessing statistics

The raw audit covered about 101.08 hours:

| Audit observation | Files |
|---|---:|
| Decode error | 8 |
| Peak outside configured range | 1,148 |
| Longer than 40 seconds | 1,500 |
| Usable-duration candidates | 16,030 |

FFmpeg 6.1.1 decoded eligible recordings to mono 16 kHz waveform files. The
preprocessed output had 17,029 clips and 74.99 hours:

| Reciter | Clips | Hours |
|---|---:|---:|
| Abdul Basit | 5,648 | 25.47 |
| Ibrahim Al-Dosary | 5,736 | 26.16 |
| Yassin Al-Jazaery | 5,645 | 23.35 |

The accepted FastConformer run used all 5,648 training clips, 500 validation
candidates, and 500 test candidates. Its 30-second loader admitted 472
validation clips. Export comparisons use the same 277 Yassin clips of at most
10 seconds: 0.459 hours and 7,088 normalized reference characters.

### 5.4 Why split by reciter

Randomly distributing ayahs from the same reciter across all splits leaks:

- voice identity;
- recording channel and compression;
- microphone/environment signature;
- stable pacing and melodic style.

The result can appear accurate while failing on a new person. A speaker-
disjoint split is more honest, although three reciters are still far too few
for a production estimate.

### 5.5 Manifest design

The project audit row carries more lineage than the NeMo serving manifest. A
conceptual audit row is:

```json
{
  "id": "warsh-abdul-basit-001-001",
  "audio": "audio/.../001001.wav",
  "text": "بسم الله الرحمن الرحيم",
  "split": "train",
  "reciter_id": "warsh-abdul-basit",
  "source_url": "...",
  "source_checksum": "...",
  "boundary_scheme": "...",
  "mapped_ayahs": ["1:1"],
  "verified": false,
  "review_status": "machine_mapped_pending_qualified_review"
}
```

`prepare_nemo_manifest.py` reduces reviewed model-ready rows to the NeMo
contract:

```json
{"audio_filepath":"/abs/clip.wav","duration":5.04,"text":"...","sample_id":"..."}
```

### 5.6 Dataset exploration checklist

Before training, calculate and visualize at least:

- file count and hours by split, reciter, surah, and duration bucket;
- duration histogram and percentiles;
- sample-rate/channel/codec distribution;
- RMS, peak, clipping rate, silence ratio, and decode failures;
- transcript character and token frequencies;
- out-of-vocabulary rate under the selected tokenizer;
- duplicate audio hashes and duplicate transcripts across splits;
- text length versus audio duration;
- extreme characters and normalization changes;
- every multi-ayah or boundary-remapped row;
- reviewed versus unreviewed hours;
- rights/consent basis per source;
- important Warsh phenomena and rare word coverage.

For the next dataset version, add ordinary users recorded on different phones,
rooms, distances, ages, dialect backgrounds, speeds, and noise conditions.
Keep all recordings from one person in exactly one split.

### Learning material

- [Hugging Face Audio Course, Unit 1](https://huggingface.co/learn/audio-course/chapter1/introduction): waveform, sampling, spectrograms, preprocessing, and streaming datasets.
- [NeMo ASR dataset and manifest documentation](https://docs.nvidia.com/nemo/speech/nightly/asr/datasets.html).
- [Google lesson on train/validation/test splits](https://developers.google.com/machine-learning/crash-course/overfitting/dividing-datasets).
- [Google Rules of Machine Learning](https://developers.google.com/machine-learning/guides/rules-of-ml/): leakage, testing, and training-serving skew.

### Exercise

Build a notebook that reads `manifest.full.audit.jsonl` and produces a data
card with the checklist above. Make the notebook fail if one reciter appears in
more than one split or one audio checksum crosses split boundaries.

---

## 6. Digital audio and the model frontend

### 6.1 PCM representation

The microphone produces signed 16-bit PCM, mono, at 16,000 samples/second.
Each integer sample is converted approximately to `[-1, 1]`:

```text
x_float = x_int16 / 32768
```

A 20 ms frame contains:

```text
16,000 samples/s × 0.020 s = 320 samples
320 samples × 2 bytes = 640 bytes
```

The frame size provides deterministic scheduling and level measurement. The
neural model still processes a longer rolling waveform, not one isolated 20 ms
frame at a time.

### 6.2 RMS microphone level

The UI level is based on root mean square amplitude:

```text
RMS = sqrt(sum(x_i²) / N) / 32768
```

RMS is an input-level indicator, not recognition confidence.

### 6.3 Pre-emphasis

The frontend emphasizes rapid changes:

```text
y[t] = x[t] - alpha × x[t-1]
```

This balances part of the spectral tilt common in speech signals.

### 6.4 Short-time Fourier transform

Speech changes over time, so the frontend analyzes overlapping windows rather
than one Fourier transform of the complete recording. A Hann window reduces
edge discontinuities. The ONNX exporter expresses the real and imaginary
Fourier kernels as fixed `Conv1d` weights for runtime portability.

For each time-frequency bin:

```text
power = real² + imaginary²
```

### 6.5 Mel filterbank, log, and normalization

The power spectrum is projected into 80 mel-frequency bins. Mel spacing spends
more resolution where human hearing distinguishes frequencies more finely.
Log compression reduces the range of energy values:

```text
log_mel = log(mel_energy + 1e-7)
```

Each feature is normalized by its mean and standard deviation over time. These
steps turn raw amplitude into a more learnable speech representation.

### Important decision

The frontend is embedded inside the ONNX graph. Research evaluation and mobile
serving therefore share pre-emphasis, filters, log guard, and normalization.
This reduces training-serving skew.

### Learning material

- [Hugging Face Audio Course, working with audio](https://huggingface.co/learn/audio-course/chapter1/introduction).
- [Stanford CS224S](https://web.stanford.edu/class/cs224s/index.html), especially the audio and speech-recognition lectures.
- [PyTorch Wav2Vec2 speech recognition tutorial](https://docs.pytorch.org/audio/main/tutorials/speech_recognition_pipeline_tutorial.html): waveform-to-emission-to-hypothesis example.

### Exercise

Load one training clip, plot waveform, STFT magnitude, and 80-bin log-mel
features. Then resample it incorrectly to 8 kHz but label it as 16 kHz and
observe why sample-rate contracts matter.

---

## 7. Tokenization and vocabulary

The accepted source model uses a 1,024-token SentencePiece vocabulary. CTC adds
one blank class at ID 1,024, giving 1,025 output classes.

SentencePiece learns reusable subword fragments instead of requiring one class
for every complete Arabic word. Its `▁` symbol marks a learned word boundary.
This helps represent rare Quranic words using a fixed vocabulary.

Example conceptually:

```text
text:   ملك يوم الدين
pieces: [▁ملك, ▁يوم, ▁ال, دين]
```

The exact segmentation depends on the bundled vocabulary.

The Flutter decoder:

1. accepts one best token ID per acoustic frame;
2. collapses adjacent duplicate IDs;
3. removes blank ID 1,024;
4. ignores unknown/control tokens;
5. concatenates pieces;
6. replaces `▁` with spaces;
7. collapses repeated whitespace.

### Decision: reuse the source vocabulary

The selected FastConformer retained its SentencePiece output structure and
adapted the encoder/CTC path to Warsh targets. Earlier Wav2Vec2 experiments used
a project vocabulary, but the accepted mobile branch is the SentencePiece
FastConformer branch.

### Learning material

- [SentencePiece official repository](https://github.com/google/sentencepiece).
- [SentencePiece paper](https://arxiv.org/abs/1808.06226).
- [Hugging Face Audio Course: CTC architectures](https://huggingface.co/learn/audio-course/en/chapter3/ctc).

### Exercise

Use `vocab.json` to print the pieces for ten Warsh words. Identify which pieces
carry `▁`, which words need multiple pieces, and whether rare pronunciation
forms fragment differently from frequent forms.

---

## 8. FastConformer architecture

### 8.1 Why not train from random weights

Twenty-five hours from one training reciter is not enough to learn robust Quran
speech recognition from scratch. Transfer learning begins with a model that
already encodes Arabic/Quran acoustic structure, then adapts it with smaller
updates.

The selected base, `mohammed/fastconformer-quran-ar`, is approximately 114.6M
parameters, 18 FastConformer blocks, and a hybrid RNN-T/CTC model. The app uses
only its encoder and CTC head.

The untouched Hafs-oriented checkpoint scored about 72.12% CER on the Warsh
validation subset. “Quran ASR” therefore did not imply “Warsh ASR.”

### 8.2 What a Conformer block contributes

A Conformer combines:

- feed-forward transformations for nonlinear representation learning;
- self-attention for long-range context;
- depthwise convolution for local acoustic patterns;
- residual connections and normalization for stable deep training.

FastConformer uses more aggressive subsampling and efficient block choices to
reduce the time sequence before expensive attention. In plain language:

- convolution hears local sound shapes;
- attention relates distant parts of the recitation;
- subsampling makes the sequence cheaper to process;
- the CTC head maps contextual acoustic frames to token classes.

### 8.3 Why CTC instead of the RNN-T branch

The source model is hybrid, but the mobile app retained only CTC because:

- greedy CTC is deterministic;
- it has a simple output tensor;
- it needs no autoregressive prediction/joint network;
- export and mobile debugging are easier;
- the page itself already supplies a strong deterministic reference.

The cost is that greedy CTC can make more spelling/boundary errors than beam
search, RNN-T decoding, or a language-model-assisted system.

### Learning material

- [NVIDIA NeMo featured ASR models](https://docs.nvidia.com/nemo/speech/nightly/asr/featured_models.html): Conformer, FastConformer, CTC, and transducer variants.
- [Fast Conformer paper](https://arxiv.org/abs/2305.05084).
- [NVIDIA FastConformer overview](https://research.nvidia.com/labs/conv-ai/blogs/2023/2023-06-07-fast-conformer/).

### Exercise

Draw one Conformer block. For each module, label whether its main purpose is
local context, long-range context, nonlinear transformation, downsampling, or
training stability.

---

## 9. CTC: the training algorithm

### 9.1 The alignment problem

A six-second recording contains 96,000 waveform samples but only a small
number of output tokens. Training data provides the transcript, not the exact
millisecond for every token. CTC learns without manual boundaries.

CTC creates a set of possible frame paths using ordinary labels plus a blank.
The collapse function `B` removes blanks and collapses adjacent repetitions.

```text
frame path: م م blank ل ل blank ك
collapse:   ملك
```

If the target contains the same token twice consecutively, a blank must
separate them so collapse does not turn two labels into one.

### 9.2 Probability and loss

For features `X`, target sequence `Y`, and every frame path `π` that collapses
to `Y`:

```text
P(Y | X) = Σ[π in B⁻¹(Y)] Π[t] P(π_t | X)
L_CTC    = -log P(Y | X)
```

The forward-backward dynamic program sums valid paths efficiently instead of
enumerating them.

### 9.3 Greedy inference

The phone does not sum paths or search a beam. It selects:

```text
best_id[t] = argmax_k log_probability[t, k]
transcript = SentencePieceDecode(B(best_id))
```

Greedy decoding is low-latency and reproducible. It can lose spaces, repeat or
drop pieces, and prefer acoustically likely spellings without a language model.

### Learning material

- [Original CTC paper by Graves et al.](https://www.cs.toronto.edu/~graves/icml_2006.pdf).
- [Hugging Face illustrated CTC explanation](https://huggingface.co/learn/audio-course/en/chapter3/ctc).
- [PyTorch Wav2Vec2 ASR tutorial](https://docs.pytorch.org/audio/main/tutorials/speech_recognition_pipeline_tutorial.html).

### Exercise

For target `[a, a, b]`, list five valid CTC paths and three invalid paths.
Explain why `[a, a, b]` collapses incorrectly without an intervening blank.

---

## 10. Fine-tuning recipe and every major decision

### 10.1 Accepted configuration

| Parameter | Value |
|---|---|
| Seed | `20260822` |
| Sample rate | 16,000 Hz |
| Duration accepted by loader | 0.5–30 seconds |
| Epochs | 4 |
| Batch size | 6 |
| Gradient accumulation | 2 |
| Effective examples/update | 12 |
| Optimizer | AdamW |
| Betas | `(0.9, 0.98)` |
| Weight decay | `0.001` |
| Encoder learning rate | `1e-5` |
| CTC-head learning rate | `5e-5` |
| Precision | BF16 autocast |
| Gradient clipping | global norm `1.0` |
| LR schedule | cosine decay, floor at 10% of initial LR |
| Model selection | lowest validation CER |

### 10.2 Staged unfreezing

Epoch 1 trained:

- the complete CTC output head;
- only the top six encoder layers.

Epochs 2–4 trained:

- the CTC head;
- all encoder layers;
- encoder pre/post modules when present.

Why: the output behavior needs to adapt to Warsh without immediately moving
every pretrained acoustic representation. Once the head and upper features
stabilize, full unfreezing allows deeper domain adaptation.

### 10.3 Differential learning rates

The head receives `5e-5`, five times the encoder’s `1e-5`.

- The head needs more movement to fit the target token distribution.
- The encoder already contains useful acoustic knowledge.
- A small encoder rate reduces catastrophic forgetting.

### 10.4 AdamW and weight decay

AdamW tracks moving averages of gradients and squared gradients, adapting the
step size per parameter. Decoupled weight decay discourages uncontrolled
weight magnitude independently of the gradient update.

### 10.5 Gradient accumulation

GPU memory limits the physical batch to six clips. The loss is divided by two
and gradients are accumulated across two batches before an optimizer step:

```text
effective batch = physical batch × accumulation
                = 6 × 2
                = 12 examples
```

### 10.6 BF16 mixed precision

The forward pass and much of the gradient computation use bfloat16, reducing
memory and increasing supported GPU throughput while preserving a wider
exponent range than FP16. Parameters/operations that require more precision
can remain in FP32 according to PyTorch autocast policy.

### 10.7 Gradient clipping

Before every optimizer step, the global gradient norm is limited to 1.0. This
protects against an unusually large batch destabilizing the update.

### 10.8 Cosine decay

After each optimizer update, both learning rates follow a cosine multiplier
that falls toward 10% of the initial rate. Large early updates adapt the model;
smaller late updates refine it.

### 10.9 Checkpoint selection

After every epoch:

1. run inference on the validation loader;
2. greedily decode CTC hypotheses;
3. compute aggregate character edit distance;
4. save `last.nemo`;
5. overwrite `best.nemo` only if validation CER improves.

The test split is not used to select an epoch.

### 10.10 Training loop pseudocode

```python
model = restore_pretrained_checkpoint()
set_decoder_to_ctc()

for epoch in range(1, 5):
    train_ctc_head = True
    train_encoder = top_6_layers if epoch == 1 else all_layers
    optimizer = AdamW(encoder_lr=1e-5, head_lr=5e-5)

    for batch in train_loader:
        with bf16_autocast():
            encoded = encoder(batch.waveform)
            log_probs = ctc_head(encoded)
            loss = ctc_loss(log_probs, batch.tokens) / 2
        loss.backward()

        if two_batches_accumulated:
            clip_global_gradient_norm(1.0)
            optimizer.step()
            cosine_decay_learning_rates()
            optimizer.zero_grad()

    validation_cer = evaluate_greedily(validation_loader)
    save_last()
    if validation_cer < best_cer:
        save_best()
```

### 10.11 What was not used in the accepted run

The repository also contains Wav2Vec2 student, pruning, and knowledge-
distillation experiments. They are valuable research history but are not the
shipped FastConformer recipe. In particular, do not describe
`runpod.mobile-student-v1.json` as the configuration of the accepted ONNX
asset.

### Learning material

- [NVIDIA NeMo fine-tuning guide](https://docs.nvidia.com/nemo/speech/nightly/asr/fine_tuning.html).
- [PyTorch automatic mixed precision examples](https://docs.pytorch.org/docs/main/notes/amp_examples.html): gradient accumulation and clipping.
- [Dive into Deep Learning optimization chapter](https://d2l.ai/chapter_optimization/index.html).
- [Hugging Face ASR fine-tuning course](https://huggingface.co/learn/audio-course/chapter5/fine-tuning).

### Exercise

Run a controlled experiment changing only one variable: staged unfreezing,
encoder LR, or augmentation. Record seed, exact data hashes, training time,
validation CER, per-word slices, and the critical Warsh regression suite.

---

## 11. Experiment history and model selection

### 11.1 Desktop Wav2Vec2 teacher/baseline

The first complete acoustic experiment adapted
`jonatasgrosman/wav2vec2-large-xlsr-53-arabic` with a project output
vocabulary. Results included:

| Evaluation | CER |
|---|---:|
| Best validation | 4.68% |
| Full 500-clip Yassin test | 6.03% |
| Common 277-clip short test, PyTorch | 4.01% |
| Common short test, 318.6 MB INT8 ONNX | 4.30% |

It validated the data and training pipeline, but the artifact was too large for
the intended mobile experience.

### 11.2 Rejected compact students

- A six-layer pruned XLS-R student reached 70.13% validation CER.
- An English-pretrained Wav2Vec2-base student reached 25.33% validation CER.

They were rejected because a smaller file is not useful if recognition quality
collapses.

### 11.3 Selected FastConformer

The Quran-specialized FastConformer was accepted because it offered a better
mobile architecture and retained usable Warsh quality after adaptation and
selective quantization. Its aggregate CER is worse than the large desktop
teacher, showing the actual accuracy/size/deployment trade-off.

### Decision principle

Model selection was multi-objective:

```text
quality + Warsh critical checks + artifact size + exportability
+ deterministic decoding + mobile latency + memory
```

No single CER or file-size number decides deployment.

### Learning material

- [Hugging Face Audio Course: pretrained ASR models](https://huggingface.co/learn/audio-course/en/chapter5/asr_models).
- [NVIDIA NeMo model-selection guide](https://docs.nvidia.com/nemo/speech/nightly/starthere/choosing_a_model.html).

### Exercise

Create a model-selection table with columns for CER, rare-word recall, model
bytes, peak RAM, median/p95 phone latency, energy, and licensing. Decide which
metrics are hard gates and which are optimization objectives.

---

## 12. Evaluation: what was measured and what was missed

### 12.1 CER

Character error rate uses Levenshtein edit distance:

```text
CER = (substitutions + insertions + deletions) / reference characters
```

The project normalizes reference and prediction consistently before aggregate
comparison. Normalization policy is part of the metric definition and must be
versioned.

### 12.2 Training curve

| Stage | Records | Character errors/reference | CER |
|---|---:|---:|---:|
| Before Warsh fine-tuning | 472 | 12,960/17,969 | 72.12% |
| Epoch 1 | 472 | 8,203/17,969 | 45.65% |
| Epoch 2 | 472 | 2,480/17,969 | 13.80% |
| Epoch 3 | 472 | 1,855/17,969 | 10.32% |
| Epoch 4 | 472 | 1,739/17,969 | 9.68% |

### 12.3 Held-out short test

| Artifact | Errors/reference | CER |
|---|---:|---:|
| Best NeMo checkpoint | 838/7,088 | 11.82% |
| Raw-audio FP32 ONNX | project report | 11.92% |
| Selectively quantized ONNX | 891/7,088 | 12.57% |

The critical Al-Fatihah sample produced `ملك يوم الدين`, not Hafs
`مالك يوم الدين`, in the accepted model check.

### 12.4 Why CER is insufficient

Aggregate CER can hide failure on rare or short words such as `فإن`, `إذا`,
`له`, `الأكمه`, `والأبرص`, and connecting-letter forms. It also does not
measure:

- tajwid rules or makhraj;
- madd duration;
- word-highlight false acceptance/rejection;
- relocation accuracy on repeated page phrases;
- robustness across ordinary users and devices;
- latency, peak RAM, battery use, or thermal throttling;
- scholarly validity of the transcripts.

### 12.5 Metrics needed next

Add at least:

- normalized CER and WER;
- per-surah CER;
- per-reciter, phone, room, age, and noise slices;
- important-word recall and confusion tables;
- page localization accuracy;
- word acceptance precision/recall/F1;
- false-green rate, especially for substitutions;
- false-red rate for correct Warsh recitation;
- mistake detection latency;
- correction recovery rate;
- real-device median, p90, and p99 inference latency;
- peak RSS and thermal/battery tests;
- confidence intervals from speaker-level bootstrap resampling.

### 12.6 Evaluation hygiene

Once test results influence a normalization rule or model choice, that test is
partly becoming a development set. Create a new untouched user test before a
public claim. Do not repeatedly optimize on the same 277 Yassin clips.

### Learning material

- [Hugging Face ASR evaluation metrics](https://huggingface.co/learn/audio-course/en/chapter5/evaluation): WER, CER, normalization, insertions/deletions/substitutions.
- [Google train/validation/test lesson](https://developers.google.com/machine-learning/crash-course/overfitting/dividing-datasets).
- [Google production monitoring lesson](https://developers.google.com/machine-learning/crash-course/production-ml-systems/monitoring).

### Exercise

Create an error-analysis dataframe with one row per reference word and columns
for surah, ayah, reciter, duration, reference, prediction, edit operations,
important Warsh category, and tracker outcome. Rank errors by user harm, not
only frequency.

---

## 13. ONNX export and quantization

### 13.1 Portable raw-audio graph

`export_fastconformer_raw_onnx.py` wraps:

```text
waveform -> portable log-mel frontend -> encoder -> CTC head
```

It first compares the portable frontend with the NeMo frontend and refuses
export if mean error exceeds 0.05. It then exports ONNX opset 17 with dynamic
batch and sample-length axes.

### 13.2 Why ONNX

ONNX separates the trained model from the Python framework. ONNX Runtime can
execute the graph inside Android/iOS without shipping PyTorch and NeMo.

### 13.3 Quantization

Quantization maps selected FP32 values to an integer representation. A simple
linear view is:

```text
real_value ≈ scale × (quantized_value - zero_point)
```

The first aggressive candidate was rejected because it changed the known Warsh
`ملك` check to Hafs `مالك`. The accepted graph dynamically quantizes selected
constant `MatMul`/`Gemm` weights to per-channel signed INT8 while retaining
convolutions and the final CTC head in floating point.

This is a good example of a domain regression gate overriding compression.

### 13.4 Accepted artifact identity

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| Mobile ONNX | 175,830,769 | `797d5706c8577dee3c877f0120ce5065b6ddf901f2245d5ca1fb09cc9df03c68` |
| Vocabulary | 10,939 | `1ab1e51d87ec2a2a5081a147712375b97cd3f010d4bbe2b45571d0e82fcbb93a` |
| Accepted NeMo checkpoint | 459,253,760 | `4bbfb0d8d6d9a95b905fa94f78ee6b68bc4475af618a25459c98460229bf813a` |

The reported server CPU real-time factor was about 0.0195 on the fixed test,
using eight threads. This is not an Android benchmark.

### Learning material

- [ONNX Runtime quantization guide](https://onnxruntime.ai/docs/performance/model-optimizations/quantization.html).
- [ONNX Runtime mobile deployment](https://onnxruntime.ai/docs/tutorials/mobile/).
- [ONNX Runtime mobile performance guidance](https://onnxruntime.ai/docs/performance/mobile-performance-tuning.html).

### Exercise

Export FP32, selectively quantized, and more aggressively quantized variants.
For each one, compare model bytes, CER, critical-word regressions, median/p95
phone latency, peak RAM, and energy. Reject any artifact that violates a hard
Warsh regression gate even if it is smaller.

---

## 14. Mobile microphone and inference pipeline

### 14.1 Capture settings

`RecordAudioCapture` requests:

- PCM16 streaming;
- 16 kHz;
- mono;
- auto gain disabled;
- echo cancellation disabled;
- noise suppression disabled.

Disabling automatic transformations makes the signal path more predictable,
but it can reduce robustness in noisy real-world conditions. This choice must
eventually be benchmarked across phones.

### 14.2 Framing and rolling buffer

Arbitrary plugin byte chunks are converted to exact 20 ms frames. A circular
buffer stores at most six seconds, or 96,000 float samples. Inference starts
after two seconds, or 32,000 samples.

### 14.3 Scheduling

The UI orchestration schedules inference about every 50 frames:

```text
50 frames × 20 ms = about 1 second between requests
```

The recognizer refuses overlapping work. Each request snapshots the latest
available two-to-six seconds while capture continues.

This is **rolling-window near-real-time**, not a cache-aware streaming encoder.
The model recomputes overlapping audio windows. A true streaming architecture
would retain encoder state and process only new chunks.

### 14.4 ONNX session

The Flutter session uses:

- CPU execution provider;
- 2 intra-operation threads;
- 1 inter-operation thread;
- memory arena enabled;
- one input tensor shaped `[1, samples]`;
- one output shaped `[1, frames, 1025]`.

Two threads favor predictable UI responsiveness and reduce CPU contention.
The app checks input/output contracts and disposes native tensors after each
inference.

### 14.5 Privacy

- No network connection is required for recognition.
- Audio remains in memory.
- Only the latest rolling window is retained.
- Reset/lifecycle events clear the buffer.
- The app does not persist a microphone recording.

### Learning material

- [ONNX Runtime mobile tutorial](https://onnxruntime.ai/docs/tutorials/mobile/).
- [Flutter architectural overview](https://docs.flutter.dev/resources/architectural-overview).
- [Dart asynchronous programming](https://dart.dev/language/async): futures and streams used by capture/inference orchestration.

### Exercise

Instrument a release/profile build on at least three Android phones. Record
window length, inference latency, UI frame time, memory, CPU utilization,
temperature, and battery drain over a 20-minute session.

---

## 15. Transcript-to-page tracking algorithm

This deterministic algorithm is as important as the acoustic model. It answers:

> Given noisy text from the last six seconds and a known Quran page, which
> page words have direct evidence, where is the user now, and is there a
> mismatch that must block future progress?

### 15.1 State

The tracker stores:

- normalized page reference words;
- accepted word indices as a set;
- confirmed possible-error indices;
- repeated error evidence counts;
- active word index;
- blocking word index.

A set is used instead of one prefix cursor so the user can start anywhere and
later recite a previous ayah.

### 15.2 Transcript preprocessing

The recognized text is normalized and split into words. The tracker repairs
two narrow CTC boundary failures only when unambiguous on the current page:

1. It splits a joined token if exactly one adjacent page-word pair has that
   concatenation, such as `يامريم -> يا مريم` where appropriate.
2. It merges two ASR words if the source has one fused lexical token, such as
   a source form corresponding to `يا` plus an addressee.

### 15.3 Candidate enumeration

For every page start, recognized-text start, and length from 2 to 10, the
algorithm compares aligned word windows. A candidate is retained only if:

- it has at least two directly supported words;
- it has at most one mismatch;
- complete phrase similarity is at least 0.68.

Direct word evidence requires:

- exact equality; or
- an audited model-equivalence rule; or
- edit similarity at least 0.72 for words longer than two letters.

Words of one or two letters require exact normalized equality. This prevents
`له`, `لا`, and `من` from passing because one character happens to be close.

### 15.4 Edit similarity

For two strings:

```text
similarity = 1 - levenshtein_distance / max(lengths)
```

Phrase similarity is the maximum of whole-string similarity and mean aligned
word similarity.

### 15.5 Candidate score

The implemented score is conceptually:

```text
score = phrase_similarity
      + accepted_fraction × 0.35
      + min(candidate_words, 6) × 0.04
      + continuity_bonus
```

Continuity bonus is 0.08 for a window overlapping the active neighborhood and
0.03 for a start within ten words. It is a preference, not a prohibition:
strong context can relocate anywhere on the page.

If a distant runner-up is within 0.025 score of the best candidate, the tracker
waits for more context instead of jumping to an ambiguous repeated phrase.

### 15.6 Anchored single words

A lone ASR word cannot establish an arbitrary page position. It is considered
only after multi-word context established an active location. It must match at
least 0.84 and be unique within the active word and nearby range.

### 15.7 Mistake barrier

After two preceding words match, a credible new mismatch can establish a
blocking word. Later page starts are ignored until that word is corrected.
Possible-error color appears after the same mismatch is observed in two
recognition windows. Evidence decays when it is not observed.

This hysteresis reduces unstable red flashes while preserving the user’s
request that the application not skip mistakes.

### 15.8 Warsh-specific gates

- Warsh `ملك` explicitly rejects recognized Hafs `مالك` in the relevant page
  context.
- The audited naql positions for `الأكمه` and `والأبرص` reject an unchanged
  Hafs-like connected surface after preceding context, while accepting narrow
  observed Warsh model outputs.
- Known acoustic equivalents remain position/word-specific rather than global.

### 15.9 What this algorithm cannot infer

Text alone cannot reliably distinguish every valid Warsh start/connection
face, phoneme duration, articulation, nasalization, or tajwid event. A
phoneme-level error system would need aligned phonetic targets, duration-aware
models, expert annotations, and a different evaluation design.

### Learning material

- [Levenshtein edit distance in the Hugging Face ASR metrics lesson](https://huggingface.co/learn/audio-course/en/chapter5/evaluation).
- [PyTorch forced-alignment tutorial](https://docs.pytorch.org/audio/main/tutorials/forced_alignment_tutorial.html): CTC trellis and alignment probability.
- The local implementation: `lib/core/recognition/recitation_progress_tracker.dart`.

### Exercise

Build a table-driven tracker test suite with columns: page words, transcript,
initial active index, accepted indices, error index, relocation flag, and
expected block. Include repeated phrases, short words, wrong substitutions,
correct retries, and starts from five different page locations.

---

## 16. CTC forced alignment research algorithm

The repository also contains `research/src/ctc_alignment/`, a separate offline
Viterbi forced aligner. It is not the current live page tracker.

### 16.1 Input and expanded target

Input is a matrix of log probabilities:

```text
[acoustic frames, vocabulary size]
```

For target `[y1, y2, ..., yU]` and blank `b`, it constructs:

```text
[b, y1, b, y2, b, ..., yU, b]
```

### 16.2 Dynamic programming transitions

At every frame/state, the best predecessor may:

1. stay in the same expanded state;
2. advance by one state;
3. skip over a blank when entering a nonblank label different from the
   previous target label.

The third transition is disabled for repeated adjacent labels.

### 16.3 Output

Backtracking returns:

- best complete path log score;
- state and vocabulary label per frame;
- half-open frame span per target token;
- word spans derived from token intervals;
- optional millisecond boundaries;
- geometric-mean diagnostic probabilities.

### 16.4 Complexity

For `T` acoustic frames and `U` target tokens:

```text
time   = O(T × U)
memory = O(T × U) for the current implementation/backtrace
```

It assumes the complete target was recited in order. It does not model restarts,
omissions, repetitions, relocation, or an online window. That is why the live
app currently uses transcript matching instead.

### Future use

A constrained online CTC alignment could eventually provide token timing and
more acoustic confidence than transcript edit distance. It still would not
become a tajwid authority without reviewed phonetic targets.

### Learning material

- [Original CTC paper](https://www.cs.toronto.edu/~graves/icml_2006.pdf).
- [PyTorch forced-alignment tutorial](https://docs.pytorch.org/audio/main/tutorials/forced_alignment_tutorial.html).
- Local package documentation: `research/README.md`.

### Exercise

Create a synthetic emission matrix for target `[a, a, b]`, run
`ctc_viterbi_align`, and visualize the trellis, backtrace, and token spans.

---

## 17. Data augmentation and the next fine-tuning cycle

The accepted script focuses on clean transfer learning. Production robustness
needs augmentation and a more diverse dataset.

### Recommended augmentation study

- room impulse response simulation;
- foreground/background noise at controlled SNR;
- phone/channel filtering and codec compression;
- gain perturbation;
- limited speed perturbation, reviewed for recitation validity;
- SpecAugment time/frequency masking;
- realistic silence, breath, restart, and repetition patterns.

Do not apply transformations merely because they are standard. Pitch or speed
changes can create inappropriate recitation examples. Have domain reviewers
approve the augmentation policy.

### Experimental design

1. Create a clean baseline with pinned data and seed.
2. Add one augmentation family.
3. Evaluate clean and noisy speaker-disjoint slices.
4. Evaluate important Warsh words and tracker behavior.
5. Keep only changes that improve intended users without unacceptable domain
   regressions.

### Learning material

- [SpecAugment paper and overview](https://research.google/pubs/specaugment-a-simple-augmentation-method-for-automatic-speech-recognition/).
- [NeMo ASR configuration and augmentation](https://docs.nvidia.com/nemo/speech/nightly/asr/configs.html).
- [NeMo ASR perturbation APIs](https://docs.nvidia.com/nemo/speech/nightly/asr/api.html).

### Exercise

Design an augmentation matrix with clean, room, noise, phone codec, and speed
slices. Decide which transforms can be generated automatically and which must
receive qualified review before becoming training labels.

---

## 18. Testing, reproducibility, and release governance

### 18.1 Software tests

The Flutter suite checks audio framing, rolling buffers, inference
orchestration, Quran pack constraints, tracker rules, critical Warsh forms,
page layout, dark mode, and small-surah regressions. The research suite checks
CTC transitions, alignment, reference loading, manifests, and pipeline logic.

Tests protect implemented contracts; they do not validate scholarly correctness
or measure field performance.

### 18.2 Reproducibility records

Pin or hash:

- Quran source commit and file;
- font;
- boundary primitives and generated mapping;
- audio source URL and archive/file checksums;
- every manifest;
- preprocessing tool/version and parameters;
- base-model snapshot revision;
- environment lock/container image;
- training config and random seed;
- checkpoint and ONNX artifacts;
- evaluation sample IDs and normalization version.

Known gap: the exact Hugging Face snapshot revision of the starting
FastConformer was not recorded in the accepted run. A clean rerun must pin it
before claiming bit-for-bit reproducibility.

### 18.3 Licensing and public release

At this snapshot:

- no top-level project code license has been selected;
- the base FastConformer model card declares CC BY 4.0;
- NeMo is Apache-2.0;
- ONNX Runtime and `flutter_onnxruntime` are MIT;
- the EveryAyah recording archives do not currently provide a sufficiently
  clear redistribution grant for this project’s raw audio/derived weights;
- the separate QuranHub Yassin mirror declares GPL-3.0, but it does not settle
  the rights of all three experimental input sources;
- KFGQPC text/font redistribution terms require authoritative confirmation.

“Visible source” is not automatically “open source.” Before publishing:

1. choose a code/documentation license;
2. preserve dependency and base-model attribution;
3. confirm Quran text/font terms;
4. obtain recording and derivative-weight permission;
5. do not publish raw recordings without rights;
6. publish model and data cards;
7. preserve the experimental/not-a-tajwid-authority warning;
8. obtain qualified Warsh review.

### Learning material

- [Flutter testing overview](https://docs.flutter.dev/testing/overview).
- [Google Rules of Machine Learning](https://developers.google.com/machine-learning/guides/rules-of-ml/).
- [TensorFlow Responsible AI Toolkit](https://www.tensorflow.org/responsible_ai).
- [Hugging Face course: building a model card](https://huggingface.co/docs/course/chapter4/4).
- Local release analysis: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

### Exercise

Create a release gate in CI that verifies hashes, runs all tests, evaluates the
critical word suite, checks model/vocabulary tensor compatibility, and refuses
packaging if the model card or third-party notices are missing.

---

## 19. What to build next

### Priority 0: truth and rights

- Qualified listening review of audio/text boundaries.
- Qualified review of model-form normalization and Warsh-specific rules.
- Recording, text/font, and derivative-weight rights confirmation.
- A fresh, untouched evaluation set owned independently from model tuning.

### Priority 1: real-user data

- Consent-based ordinary-user recordings.
- Multiple phones, rooms, distances, ages, and reading speeds.
- More than one reciter per split.
- Noise and channel metadata.
- Carefully reviewed error/mistake annotations.

### Priority 2: better metrics

- Per-word and per-Warsh-phenomenon reports.
- Tracker false-green/false-red metrics.
- Device latency/memory/energy matrix.
- Confidence intervals and failure examples.

### Priority 3: model/runtime improvements

- Compare smaller FastConformer/streaming variants.
- Evaluate cache-aware streaming instead of recomputing six seconds.
- Consider constrained CTC beam search or page-aware decoding locally.
- Explore quality-preserving static/dynamic quantization and hardware
  execution providers.
- Train with reviewed augmentation.

### Priority 4: pronunciation-level feedback

To evaluate madd, hamza realization, makhraj, or tajwid, create a separate
research track:

1. define a scholarly phonetic/recitation annotation schema;
2. collect expert-reviewed audio with phone/phoneme boundaries;
3. model duration and pronunciation explicitly;
4. test inter-annotator agreement;
5. separate textual memorization mistakes from tajwid feedback;
6. communicate uncertainty and permitted reading variants.

Do not simulate this capability with more fuzzy spelling rules.

---

## 20. A 12-week course plan based on this project

This path assumes Python, SQL/data-pipeline experience, and limited deep
learning background. Spend 6–10 hours/week.

### Week 1 — ML foundations

**Study**

- Google ML Crash Course: linear regression, loss, gradient descent, neural
  networks, generalization.
- Dive into Deep Learning: preliminaries and linear models.

**Project lab**

- Plot the saved FastConformer training curve.
- Explain parameter, gradient, learning rate, epoch, and validation in your own
  words.

### Week 2 — Audio fundamentals

**Study**

- Hugging Face Audio Course Unit 1.
- Stanford CS224S audio/speech materials.

**Project lab**

- Visualize waveform, RMS, STFT, and mel features for several reciters.
- Compare silence, loudness, and duration distributions.

### Week 3 — Dataset engineering

**Study**

- NeMo manifest documentation.
- Google dataset-splitting lesson and Rules of ML.

**Project lab**

- Build the full data-quality report.
- Check speaker leakage, duplicates, malformed audio, and normalization drift.

### Week 4 — Tokenization and Arabic normalization

**Study**

- SentencePiece README and paper.
- Unicode Arabic/Quranic code points.

**Project lab**

- Inspect tokenizer pieces and Quran normalization deltas.
- Write positive and negative tests for one new candidate rule without changing
  code yet.

### Week 5 — Neural speech recognition

**Study**

- Hugging Face Audio Course ASR unit.
- PyTorch Wav2Vec2 ASR tutorial.

**Project lab**

- Run an existing model on ten clips and inspect frame emissions and decoded
  tokens.

### Week 6 — CTC mathematics

**Study**

- Hugging Face CTC explanation.
- Original CTC paper, focusing on the collapse map and forward-backward idea.

**Project lab**

- Implement a small CTC collapse function.
- Visualize synthetic paths for repeated labels.

### Week 7 — Conformer/FastConformer

**Study**

- NeMo featured-model documentation.
- FastConformer paper.

**Project lab**

- Inspect the NeMo checkpoint config and list tensor/module sizes.
- Estimate which components dominate parameters and compute.

### Week 8 — Fine-tuning

**Study**

- NeMo fine-tuning guide.
- PyTorch AMP, accumulation, and gradient clipping examples.

**Project lab**

- Run a smoke fine-tune on a small reviewed subset.
- Log loss, gradient norms, learning rates, and validation predictions.

### Week 9 — Evaluation and error analysis

**Study**

- Hugging Face WER/CER lesson.
- Google production monitoring and data-split guidance.

**Project lab**

- Produce per-surah and important-word reports.
- Manually classify the top 50 harmful failures.

### Week 10 — Alignment and tracker algorithms

**Study**

- PyTorch forced-alignment tutorial.
- Local `ctc_alignment` README and tracker tests.

**Project lab**

- Visualize one forced-alignment trellis.
- Add table-driven tracker ambiguity and correction tests.

### Week 11 — ONNX and mobile inference

**Study**

- ONNX Runtime quantization and mobile tutorials.
- Flutter architecture and testing guides.

**Project lab**

- Benchmark FP32/INT8 variants on a phone.
- Profile CPU, memory, latency, and UI responsiveness.

### Week 12 — Responsible release

**Study**

- TensorFlow Responsible AI resources.
- Hugging Face model cards.
- Local third-party notices and open-source report.

**Project lab**

- Draft a data card, model card, and evaluation card.
- Produce a release checklist signed by engineering, rights, and qualified
  Warsh reviewers.

---

## 21. Online learning index by subject

| Subject | Best starting resource | Next depth |
|---|---|---|
| ML fundamentals | [Google ML Crash Course](https://developers.google.com/machine-learning/crash-course/) | [Dive into Deep Learning](https://d2l.ai/) |
| Audio data/DSP | [HF Audio Unit 1](https://huggingface.co/learn/audio-course/chapter1/introduction) | [Stanford CS224S](https://web.stanford.edu/class/cs224s/index.html) |
| ASR overview | [HF ASR Unit](https://huggingface.co/learn/audio-course/en/chapter5/introduction) | [PyTorch ASR tutorial](https://docs.pytorch.org/audio/main/tutorials/speech_recognition_pipeline_tutorial.html) |
| CTC | [HF illustrated CTC](https://huggingface.co/learn/audio-course/en/chapter3/ctc) | [Original CTC paper](https://www.cs.toronto.edu/~graves/icml_2006.pdf) |
| Tokenization | [SentencePiece README](https://github.com/google/sentencepiece) | [SentencePiece paper](https://arxiv.org/abs/1808.06226) |
| Conformer | [NeMo model overview](https://docs.nvidia.com/nemo/speech/nightly/asr/featured_models.html) | [FastConformer paper](https://arxiv.org/abs/2305.05084) |
| ASR datasets | [NeMo dataset docs](https://docs.nvidia.com/nemo/speech/nightly/asr/datasets.html) | [Google split lesson](https://developers.google.com/machine-learning/crash-course/overfitting/dividing-datasets) |
| Fine-tuning | [NeMo fine-tuning](https://docs.nvidia.com/nemo/speech/nightly/asr/fine_tuning.html) | [HF ASR fine-tuning](https://huggingface.co/learn/audio-course/chapter5/fine-tuning) |
| Optimization/AMP | [PyTorch AMP examples](https://docs.pytorch.org/docs/main/notes/amp_examples.html) | [D2L optimization](https://d2l.ai/chapter_optimization/index.html) |
| Augmentation | [SpecAugment](https://research.google/pubs/specaugment-a-simple-augmentation-method-for-automatic-speech-recognition/) | [NeMo augmentation config](https://docs.nvidia.com/nemo/speech/nightly/asr/configs.html) |
| ASR evaluation | [HF WER/CER lesson](https://huggingface.co/learn/audio-course/en/chapter5/evaluation) | [Google Rules of ML](https://developers.google.com/machine-learning/guides/rules-of-ml/) |
| Forced alignment | [PyTorch alignment tutorial](https://docs.pytorch.org/audio/main/tutorials/forced_alignment_tutorial.html) | Local `research/src/ctc_alignment/` |
| ONNX/quantization | [ORT quantization](https://onnxruntime.ai/docs/performance/model-optimizations/quantization.html) | [ORT mobile](https://onnxruntime.ai/docs/tutorials/mobile/) |
| Flutter architecture | [Flutter architecture guide](https://docs.flutter.dev/app-architecture/guide/) | [Flutter testing](https://docs.flutter.dev/testing/overview) |
| Responsible ML | [TensorFlow Responsible AI](https://www.tensorflow.org/responsible_ai) | [HF model cards](https://huggingface.co/docs/course/chapter4/4) |

---

## 22. Glossary

| Term | Meaning here |
|---|---|
| Acoustic model | Neural network mapping waveform to token probabilities |
| Alignment | Mapping target tokens/words to acoustic frames |
| ASR | Automatic speech recognition |
| BF16 | 16-bit floating format with a wide exponent range |
| CER | Character error rate |
| Checkpoint | Saved trainable model state/artifact |
| CTC | Loss/decoding framework for unsegmented sequence labels |
| CTC blank | Special “no label” class used in CTC paths |
| Epoch | One pass through the training loader |
| Fine-tuning | Continuing training from pretrained weights |
| Gradient | Direction and magnitude indicating how weights affect loss |
| Inference | Running fixed weights on new input |
| INT8 | 8-bit integer representation used for selected quantized weights |
| Levenshtein distance | Minimum insertions, deletions, and substitutions |
| Logit/log probability | Per-class score emitted by the network |
| Manifest | JSONL mapping audio paths to duration, text, and metadata |
| Mel spectrogram | Time-frequency speech representation on a perceptual scale |
| ONNX | Portable model graph format |
| Optimizer | Algorithm that updates trainable parameters |
| PCM16 | Signed 16-bit raw audio samples |
| RNN-T | Autoregressive transducer ASR objective/decoder family |
| SentencePiece | Fixed-vocabulary subword tokenizer |
| Speaker-disjoint | No speaker identity shared across dataset splits |
| STFT | Short-time Fourier transform |
| Tracker | Deterministic algorithm mapping transcript to page state |
| Training-serving skew | Difference between training and runtime processing |
| WER | Word error rate |

---

## 23. Final mental model

The project is not one algorithm. It is a chain of contracts:

```text
rights-reviewed audio/text pairing
    -> deterministic preprocessing
    -> speaker-disjoint manifests
    -> pretrained FastConformer adaptation with CTC
    -> checkpoint selection on validation CER
    -> ONNX frontend parity and selective quantization
    -> bounded local mobile inference
    -> greedy SentencePiece CTC transcript
    -> narrow Arabic/Warsh comparison normalization
    -> conservative page-location and mistake state machine
    -> Quran reader UI
```

An error at any boundary can look like “the model failed,” even when the cause
is a wrong verse join, Unicode normalization, token boundary, mobile sample
rate, quantization regression, ambiguous repeated phrase, or UI state bug.

That is the most important engineering lesson in this repository: model quality
is necessary, but the reliability of the complete data-and-software system is
what the user experiences.

