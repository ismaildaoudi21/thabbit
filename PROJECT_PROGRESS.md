# Project progress and validated findings

This file is the durable engineering log for Quran Warsh Hifdh. Add an entry whenever a meaningful milestone is completed or a useful source, dataset, tool, constraint, or failure mode is validated. Record evidence and limitations; do not turn assumptions into claims.

## Logging rules

- Include the date, roadmap phase, outcome, evidence, and remaining limitation.
- Link primary sources whenever possible.
- Record exact versions, commits, and checksums for Quran data and model artifacts.
- Never describe Quran text, normalization, model accuracy, latency, or device performance as verified without the corresponding review or measurement.
- Keep display text immutable after review. Store acoustic/model normalization separately.

## 2026-08-10 — Phase 0 Flutter prototype

Outcome:

- Created a Flutter project with Android, iOS, and web runners.
- Implemented a responsive Arabic Al-Fatihah recitation screen.
- Added deterministic demo highlighting with start, pause, resume, reset, progress, and completion states.
- Added a visible notice that demo highlighting does not use a microphone or speech recognition.

Evidence:

- `flutter analyze`: no issues found.
- `flutter test`: all tests passed.

Limitation:

- The initial Quran asset was an unverified engineering seed and was mistakenly presented too prominently as Warsh.

## 2026-08-11 — Incorrect Hafs form discovered

Finding:

- The initial seed contained `مَالِكِ`, the Hafs form, instead of the Warsh form `مَلِكِ` in Al-Fatihah.
- This demonstrated that changing a label to “Warsh” is not evidence that the underlying orthography is Warsh.

Decision:

- Quarantine the handwritten seed.
- Do not release Quran display text without source provenance and qualified review.
- Add a regression test that rejects `مَالِكِ` in this Warsh Al-Fatihah pack.

## 2026-08-11 — quran.ai MCP evaluated

Finding:

- Repository: <https://github.com/quran/quran-mcp>
- Remote MCP: <https://mcp.quran.ai>
- The README advertises multiple qira'at, but the deployed server exposed only generic Arabic editions when checked.
- Explicit requests for `ar-warsh` and `warsh` returned `unresolved_edition`.

Decision:

- Do not substitute the MCP's default Uthmani/Hafs-oriented text for Warsh.
- Re-evaluate the MCP later if it publishes an explicit Warsh edition ID.

## 2026-08-11 — Authoritative Warsh dataset found

Finding:

- Official provider: King Fahd Glorious Quran Printing Complex (KFGQPC).
- Official developer portal: <https://qurancomplex.gov.sa/quran-dev/>
- Official Warsh information: <https://qurancomplex.gov.sa/warsh/>
- Developer mirror: <https://github.com/thetruetruth/quran-data-kfgqpc/tree/main/warsh>
- Cross-validation/metadata project: <https://github.com/quran-center/quran-meta>
- The KFGQPC package provides the complete Warsh text in JSON, CSV, SQL, XML, XLSX, and HTML, plus the matching Unicode font.
- The source has 6,214 numbered ayahs. Its whitespace-delimited display text yields 77,861 surface-word records; Al-Fatihah has 25 numbered words plus the four-word unnumbered basmala.

Pinned artifacts:

- Upstream repository commit: `281dbbe8eed1370daa5a023b6cd81655cbfd6473`
- Source file: `warsh/data/warshData_v10.json`
- Source SHA-256: `af16278fdd34c0ef2143dd8463d31c055fd01f1b45cc500a70321bd259269a40`
- Font file: `warsh/font/warsh.10.ttf`
- Font SHA-256: `e6347a1b4cf0ca32e9cb187a7db8c9ecee0d5e384269ca6a943373a34ff747fb`
- Retrieval date: 2026-08-11

Important rendering constraint:

- The KFGQPC Warsh text uses Warsh/Maghribi Unicode conventions and must be rendered with its matching font. A Hafs-oriented font can distort or misplace marks.

Licensing/usage constraint:

- The KFGQPC developer platform explicitly makes the package available for applications, software, publishing, and research. Preserve attribution and source integrity, and re-check the current KFGQPC usage policy before redistribution or public release.

## 2026-08-11 — KFGQPC Al-Fatihah integrated

Outcome:

- Replaced the handwritten display seed with 29 source-locked KFGQPC Warsh word records.
- Extracted the unnumbered basmala verbatim from KFGQPC Warsh ayah 27:30.
- Corrected the third numbered ayah to `مَلِكِ يَوْمِ اِ۬لدِّينِۖ`.
- Bundled `warsh.10.ttf` and applied it only to Quran display words.
- Added source provider, URLs, commit, retrieval date, and SHA-256 checksums to the data pack.
- Added schema, unique-ID, contiguous-position, and Warsh/Hafs regression tests.

Verification:

- Byte-for-byte source comparison for all seven Al-Fatihah ayahs: passed.
- Basmala comparison against the four corresponding words in KFGQPC Warsh 27:30: passed.
- `flutter analyze`: no issues found.
- `flutter test`: 3 tests passed.

Review status:

- Display source: official KFGQPC dataset.
- App extraction: pending qualified Warsh reviewer approval.
- Model normalization: preliminary and pending qualified review.
- Speech recognition/alignment: not implemented.

## Next high-value steps

1. Ask a qualified Warsh reviewer to compare the app rendering against the referenced KFGQPC edition on Android and iPhone.
2. Record reviewer name, review date, accepted source revision, and any corrections in the data pack.
3. Turn normalization into a versioned, tested transformation/mapping pipeline without reconstructing display text.
4. Implement the model-independent offline CTC forced-aligner research increment.
5. Do not replace demo tracking with microphone tracking until real adapters and deterministic tests exist.

## 2026-08-11 — Offline CTC Viterbi aligner implemented

Roadmap phase:

- Phase 1 — desktop alignment proof, first model-independent increment.

Outcome:

- Added an isolated Python package under `research/`; Flutter has no dependency on NumPy or research tooling.
- Implemented blank-expanded CTC Viterbi dynamic programming over a known target sequence.
- Implemented the standard stay, one-state advance, and conditional two-state skip transitions.
- Adjacent repeated target labels correctly require an intervening blank frame.
- Added deterministic backtracking, complete-path validation, and deterministic tie-breaking.
- Added target-token spans, mapped word spans, total path score, per-token diagnostics, and optional millisecond boundaries.
- Added a CLI for `.npy` and `.npz` emission arrays plus a versioned reference JSON file.
- Added explicit input validation for dimensions, vocabulary bounds, blank usage, NaN/infinity, positive log probabilities, and word intervals.
- Documented mathematical assumptions, schemas, complexity, score semantics, and known limitations.

Verification:

- Python version: 3.14.0.
- NumPy version: 2.5.2.
- Pytest version: 9.1.1.
- `python -m pytest`: 13 tests passed after final input-validation tightening.

Important limitations:

- This is offline forced alignment over saved model emissions, not speech recognition by itself.
- It assumes the full known target is recited in order.
- It does not yet handle omissions, user restarts, repeated words, VAD, online windows, or UI stabilization.
- Diagnostic probabilities are not calibrated confidence scores.
- A production Warsh acoustic vocabulary and reviewed pronunciation-token mapping still need to be defined.

Next algorithmic step:

- Run the aligner against emissions from an existing Arabic/Quranic CTC checkpoint on licensed, verified Warsh recordings, then compare its word boundaries with human-reviewed timestamps.

## 2026-08-11 — Real microphone capture connected

Outcome:

- Added a platform audio adapter using `record` 7.1.1.
- Captures mono signed PCM16 at 16 kHz and chunks arbitrary plugin buffers into deterministic 20 ms frames.
- Derives frame timestamps from sample counts rather than wall-clock callbacks.
- Added normalized RMS input metering and captured-duration feedback to the Arabic UI.
- Added start, pause, resume, reset, background-pause, permission-denial, and device-error handling.
- Added Android `RECORD_AUDIO` permission and the iOS microphone usage description; the current Flutter build resolves to Android minimum SDK 24.
- Audio stays in memory only and is neither uploaded nor persisted.

Test coverage:

- Fixed-frame chunking across arbitrary input buffer boundaries.
- PCM16 little-endian RMS calculation.
- Timestamp reset behavior.
- UI start/pause flow through an injected fake microphone adapter.
- `flutter analyze`: no issues found.
- `flutter test`: 6 tests passed.
- `flutter build apk --debug`: passed; microphone permission is present in the merged manifest.

Important boundary:

- Microphone capture is real, but word recognition is not yet active.
- The app does not fabricate Quran highlighting from a timer or audio volume.
- Connecting capture to the CTC aligner still requires a compatible Warsh/Arabic acoustic checkpoint, its exact vocabulary, the matching feature extractor, and mobile inference integration.

## 2026-08-11 — Complete desktop CTC model pipeline added

Roadmap phase:

- Phase 1 — trainable desktop acoustic-model baseline.

Baseline decision:

- Fine-tune the Arabic CTC checkpoint `jonatasgrosman/wav2vec2-large-xlsr-53-arabic` as the first measured baseline.
- Pin upstream revision `3a200094b44306af86f8732637089706f0277293` in the example configuration.
- Replace its output projection with a versioned project vocabulary while retaining the Arabic-adapted acoustic encoder.
- Use normalized float32 16 kHz waveform input; this Wav2Vec2 baseline contains its convolutional feature encoder and must not receive a separate log-Mel frontend.

Implemented:

- Strict JSONL manifest loader requiring `warsh-an-nafi`, explicit licensing/source metadata, and `verified=true`.
- Required train/validation/test splits with reciter-disjoint leakage checks.
- Minimal transcript canonicalization that preserves Quranic characters and does not derive model text from display text.
- Deterministic character vocabulary with stable blank, unknown, and word-delimiter IDs.
- Explicit Al-Fatihah word/token reference generation for the existing CTC aligner.
- Audio decoding, mono conversion, 16 kHz resampling, finite/range checks, and duration-contract enforcement.
- Dynamic waveform/label batching and full PyTorch fine-tuning loop.
- AdamW, warmup/linear decay, accumulation, clipping, mixed precision, frozen feature encoder option, gradient checkpointing, validation CER, early stopping, and untouched test evaluation.
- Safetensors checkpoint, processor, metrics, checksum, and model-manifest outputs.
- Inference CLI producing saved frame-level log probabilities and optional forced-alignment JSON.
- ONNX export with graph validation, deterministic PyTorch/ONNX Runtime parity checking, checksums, and optional experimental dynamic INT8 output.
- Raw model audio, evaluation recordings, manifests, artifacts, and weights are excluded from source control by default.

Verification:

- `python -m compileall -q research/src research/tests`: passed.
- All four model CLI help paths load successfully without heavyweight dependencies.
- `pip install --dry-run -e ".[model,export]"`: dependency resolution passed on Python 3.14.
- `python -m pytest`: 20 tests passed, including 7 new model-pipeline tests.
- `flutter analyze`: no issues found.
- `flutter test`: 6 tests passed.

Not produced in this step:

- No audio dataset was supplied, so no trained weights or accuracy numbers exist.
- Heavy model dependencies and the 1.2+ GB upstream checkpoint were not downloaded into the project workspace.
- The baseline is full-waveform and large; streaming, stabilization, model reduction, mobile runtime integration, and real-device measurement remain separate acceptance gates.

## 2026-08-22 — Three-reciter Warsh audio source integrated

Roadmap phase:

- Phase 1 — reproducible data acquisition and provenance audit.

Validated sources:

- Live API and documentation: <https://github.com/NextTokens/quranapi>
- EveryAyah Warsh catalog: <https://everyayah.com/data/warsh/>
- Yassin Al-Jazaery mirror: <https://github.com/QuranHub/quran-audio-warsh-aljazaery>
- The live API exposes three Warsh IDs: Abdul Basit, Ibrahim Al-Dosary, and Yassin Al-Jazaery.
- Range requests against all three Al-Fatihah endpoints returned valid MP3 data.

Implemented:

- Added `ctc_model.fetch_warsh`, a dependency-free, retrying, atomic downloader.
- Locked the importer to the pinned KFGQPC Al-Fatihah model-word pack.
- Added an explicit regression that requires `ملك يوم الدين` and rejects `مالك`.
- Added SHA-256, byte size, exact URL, upstream path, reciter, split, text-pack ID, and numbering warning to every manifest row.
- Assigned one reciter to each split so the audit corpus is speaker-disjoint.
- Generated manifests remain `verified=false` until each audio/transcript pair is listened to and approved; the training loader therefore fails closed.

Critical numbering finding:

- The API/EveryAyah catalog uses 6,236-style verse filenames.
- The official KFGQPC Warsh text contains 6,214 numbered ayahs.
- The importer supports only Al-Fatihah. Full-corpus joining by raw ayah number is prohibited until a reviewed cross-enumeration mapping exists.

RunPod state:

- `runpodctl 2.11.0` authentication succeeds.
- Account balance checked on 2026-08-22: `$0`; current spend `$0/hour`; no pods or network volumes.

## 2026-08-22 — Full EveryAyah corpus acquired and GPU experiment started

Roadmap phase:

- Phase 1 — complete source-locked corpus construction, automated integrity audit, and experimental acoustic baseline.

Infrastructure:

- Funded RunPod account balance was `$10`; spend limit remains `$80`.
- Persistent 50 GB network volume `wgtzt1dwfa` (`warsh-ctc-data`) was created in `EUR-IS-1`.
- Secure-cloud RTX 4090 pod `xoz8g2vt0ewsdn` runs the official `runpod-torch-v280` template at `$0.74/hour`.
- Verified runtime: PyTorch `2.8.0+cu128`, NVIDIA RTX 4090, 24 GB VRAM, driver `580.159.04`.

Complete sources and locks:

- EveryAyah Abdul Basit: 6,214 MP3 files, archive size `1,983,091,468` bytes.
- EveryAyah Ibrahim Al-Dosary: 6,236 MP3 files, archive size `2,194,175,572` bytes.
- EveryAyah Yassin Al-Jazaery: 6,237 MP3 files, archive size `667,835,522` bytes; extra `001000.mp3` is intentionally excluded.
- Every MP3 passed ZIP CRC and its EveryAyah `000_checksum.md5` entry before manifest construction.
- Pinned KFGQPC Warsh text: commit `281dbbe8eed1370daa5a023b6cd81655cbfd6473`, SHA-256 `af16278fdd34c0ef2143dd8463d31c055fd01f1b45cc500a70321bd259269a40`.
- Pinned Quranpedia counting-system map: commit `076255281ec6f76241d7e901e27072733d02a18d`; Kufi-to-Last-Madinan map SHA-256 `440414dcb278f78a3afff6c6b12157d8bb983fe13871c1065c0c900ab224801b`.
- Boundary primitives SHA-256: `63f7bed237871b174a342d5a88688302c06929105af8dc3c3810b4e795a7e6f1`.

Important catalog finding:

- Ibrahim and Yassin use Kufi 6,236 boundaries.
- The Abdul archive is a hybrid: Last-Madinan boundaries generally, but Kufi boundaries in Surahs 26 and 67. Its actual files contain `026227.mp3` instead of Last-Madinan `067031.mp3`.
- The corpus builder now encodes this exact rule. Strict expected/actual filename comparison passes for all three reciters; no filename-based text substitution is performed.

Generated corpus:

- `ctc_model.full_corpus` creates 18,686 source-locked candidate rows: 6,214 train, 6,236 validation, and 6,236 test.
- Every row has an upstream MD5, exact source URL, reciter, boundary scheme, target Warsh ayah mapping, and partial-boundary flag.
- The candidate acoustic normalization preserves Warsh `ملك يوم الدين`; it does not substitute Hafs `مالك`.
- All rows remain `verified=false` with `machine_mapped_pending_qualified_review` status.

Audio audit and preprocessing:

- Full libsndfile decode audit covered 18,686 files and 101.08 source hours.
- It found 1,500 definite clips over 40 seconds, 1,148 peak-range anomalies, and 8 libsndfile decode errors; several peak anomalies were libmpg123 decoder spikes rather than checksum failures.
- FFmpeg 6.1.1 successfully decoded the troublesome files and converted every duration-eligible item to mono 16 kHz PCM16 WAV.
- Final preprocessed corpus: 17,029 clips / 74.99 hours; 1,657 clips over 40 seconds excluded; zero FFmpeg conversion failures.
- Speaker-disjoint experimental subset: 5,648 Abdul train clips (25.47 h), 500 Ibrahim validation clips (1.97 h), and 500 Yassin test clips (1.57 h).

Automated acoustic diagnostic:

- Pinned base checkpoint: `jonatasgrosman/wav2vec2-large-xlsr-53-arabic@3a200094b44306af86f8732637089706f0277293`.
- Stratified 55-clip GPU audit mean loose CER: `0.1287242`; 49/55 clips had loose CER at or below 0.25.
- Abdul's `ملك يوم الدين` was predicted exactly after loose normalization.
- Abdul boundary probes `26:226`, `26:227`, `67:29`, and `67:30` produced plausible matching predictions with loose CER `0.04`, `0.135135`, `0.09375`, and `0.08`.
- This is strong automated evidence for the mapping, not qualified Quran review.

Training safety and initialization:

- Production preparation/training remains fail-closed on `verified=false`.
- A separate explicit `allow_unverified_experimental` switch can create a research-only checkpoint; its model manifest says `experimental_trained_on_unverified_machine_mapped_audio` and `not_for_quran_guidance=true`.
- The project now transfers all 34 matching output tokens from the pinned Arabic CTC head instead of randomizing the entire output projection.
- In a 64/16/16 smoke run, one-epoch validation CER improved from `2.2233` with a random head to `0.182524` with token transfer.
- The three-epoch full experimental run completed on the persistent RunPod volume. Its result must not be integrated as an approved Quran guide until held-out qualified Warsh review is completed.
- Paid infrastructure was created for this experiment: an RTX 4090 pod and a persistent 50 GB network volume.

## 2026-08-22 — Experimental CTC training and export completed

Training result:

- The three-epoch speaker-disjoint experiment completed successfully.
- Best validation CER: `0.046834180401842965`.
- Full 500-clip Yassin Al-Jazaery held-out test CER: `0.060252758988964046`.
- The PyTorch checkpoint remains explicitly labeled `experimental_trained_on_unverified_machine_mapped_audio` and `not_for_quran_guidance=true`.
- PyTorch weights SHA-256: `ed0628a79fcce03b49ef9c8523282651c00ed65701ac2f7fa4ccd44b8c772dd4`.

ONNX export findings:

- The FP32 ONNX model passed dynamic-length parity checks at 8,000, 16,000, and 48,000 samples with a maximum absolute logit error of `0.00028967857360839844`.
- FP32 ONNX SHA-256: `0edd1bfb6c44349dfa772b7de395372966919d967a08ca224a42c48192aa74bb`.
- A first fully quantized INT8 export was rejected because it changed the critical Yassin Al-Fatihah prediction from Warsh `ملك يوم الدين` to Hafs `مالك يوم الدين`, despite acceptable aggregate CER.
- The canonical INT8 v2 export uses per-channel dynamic quantization while keeping the final CTC output head in FP32. It preserved `ملك يوم الدين` exactly.
- On the identical 277-clip held-out subset limited to recordings at most 10 seconds, INT8 v2 CER was `0.04303047404063205`; the PyTorch model CER on the same subset was `0.040067720090293454`.
- INT8 v2 SHA-256: `66cc7077755d2dd717bb9e73cfecb103cccbbbc121bfac2fb98836edce5eb968`; size: `318,554,928` bytes.

Mobile readiness decision:

- The current large acoustic model is a useful research baseline, but it is not integrated into the Flutter application as live recognition.
- The 304 MB INT8 artifact is too large for a comfortable app bundle and long full-verse inputs are too slow because transformer attention cost grows sharply with audio length.
- The next model milestone is a smaller streaming or windowed student model, followed by real Android latency and memory benchmarks.
- Qualified Warsh review is still required before any checkpoint can guide Quran recitation.

Local artifact backup:

- PyTorch, FP32 ONNX, INT8 v2 ONNX, tokenizer files, manifests, metrics, audit reports, and evaluation records are stored under `research/artifacts/warsh-ctc-experimental-v1/`.
- All three large local artifacts were checksum-verified after transfer from RunPod.

RunPod shutdown and balance:

- The RTX 4090 pod `xoz8g2vt0ewsdn` was stopped after the local backup and checksum verification completed.
- The persistent 50 GB network volume `wgtzt1dwfa` remains available so the full corpus, prepared data, and checkpoints are not lost.
- Balance after stopping the GPU: `$8.2975102223`; current infrastructure spend: `$0.005/hour`; spend limit: `$80`.

## 2026-08-22 — Reciter-specific audio boundaries audited

Outcome:

- Downloaded all 21 Al-Fatihah MP3s from the three live Warsh reciters.
- Verified MP3 structure, exact SHA-256, decoding, 16 kHz conversion, and the
  model duration contract for every recording.
- Total decoded audio is 133.919 seconds; individual clips range from 3.474 to
  17.698 seconds.
- Added `ctc_model.audit_base_model`, which greedy-decodes an audit manifest with
  the pinned Arabic checkpoint without granting transcript approval.

Critical boundary correction:

- The directories do not share a single numbering scheme.
- Abdul Basit files 001001-001007 contain native Warsh ayahs 1-7; the third file
  acoustically decodes as `ملك يوم الدين`, not Hafs `مالك`.
- Ibrahim Al-Dosary and Yassin Al-Jazaery use file 001001 for the basmala,
  files 001002-001006 for Warsh ayahs 1-5, and file 001007 for Warsh ayahs 6-7
  combined.
- The downloader now stores a reciter-specific boundary scheme, the source
  file number, the exact target Warsh ayah list, and an explicit basmala flag.
- The earlier global mapping was never training-eligible because all audit rows
  remained `verified=false`; it was replaced before any model training.
- Every row covering Warsh ayah 3 now carries a mandatory review check for the
  short `مَلِكِ` versus Hafs `مَالِكِ`; a general Arabic ASR prediction is not
  accepted as qirāʾa certification.

Verification:

- `python -m compileall -q research/src research/tests`: passed.
- `python -m pytest research/tests`: 25 tests passed.
- The regenerated audit manifest has 21 rows and zero verified rows.
- No RunPod pod, volume, or billable resource was created during the data audit.

RunPod balance update:

- Rechecked with authenticated `runpodctl 2.11.0` on 2026-08-22.
- Available balance is now `$10`; current spend remains `$0/hour` and the spend
  limit is `$80`.
- A paid pod is intentionally deferred because all 21 rows are still
  `verified=false` and 133.919 seconds is only an engineering audit set, not a
  meaningful training corpus.

Local application verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 6 tests passed.
- `flutter build apk --debug --no-pub`: passed.
- Debug APK SHA-256:
  `50f7f73cffd111444f91463b05d8a92889feec39e5a493a5cbda9587c5d852cb`.
- RunPod pod list is empty after verification; current infrastructure spend
  remains `$0/hour`.

## 2026-08-22 — Compact Quran FastConformer Warsh adaptation

Roadmap phase:

- Phase 2 — mobile-oriented acoustic model and live microphone integration.

Foundation-model decision:

- Two first student candidates were rejected rather than shipped: a six-layer
  layer-pruned XLS-R student reached `0.701278` validation CER after two epochs,
  and an English-pretrained Wav2Vec2 Base student reached `0.253313` after three.
- Registry research found the Quran-specific checkpoint
  `mohammed/fastconformer-quran-ar`
  (<https://huggingface.co/mohammed/fastconformer-quran-ar>), licensed
  CC-BY-4.0. Its model card reports
  an 18-layer, 114.6M-parameter FastConformer Hybrid RNNT/CTC architecture and
  cache-aware streaming support.
- The checkpoint is Hafs-trained, so it was never accepted unchanged. Its
  baseline CER on this project's speaker-disjoint Warsh validation data was
  `0.7212421392398018`.

Warsh adaptation:

- Converted the existing manifests to NeMo format without changing the
  reciter split: 5,648 Abdul Basit train, 500 Ibrahim Al-Dosary validation, and
  500 Yassin Al-Jazaery test rows.
- Fine-tuned only the deployable encoder and CTC head. The RNNT decoder was not
  optimized and is excluded from the mobile export.
- The first phase trained the CTC head and top six encoder blocks; later phases
  unfroze the full encoder at a lower learning rate.
- Best validation CER after four epochs: `0.09677778396126663` on the 472
  validation clips at most 30 seconds (28 longer clips were outside the model's
  training-duration contract).
- Untouched held-out Yassin test CER: `0.11822799097065463` on the same 277
  clips at most 10 seconds used for the earlier mobile comparison.
- Critical Warsh test `warsh-yassin-al-jazaery-001-004` was exact:
  reference and prediction were both `ملك يوم الدين`; Hafs `مالك` was not
  produced.

Application work completed before artifact bundling:

- Added an ONNX Runtime recognizer abstraction, a bounded six-second rolling
  audio buffer, CTC vocabulary decoding, and recitation-progress tracking.
- Connected real 16 kHz microphone PCM to scheduled local inference rather than
  timer-based highlighting.
- Added an explicit progress safeguard that rejects Hafs `مالك` where the
  nearby Warsh reference expects `ملك`.
- Added Android ONNX keep rules and raised the iOS deployment target to 16 for
  the current runtime plugin.
- `flutter analyze`: no issues found.
- `flutter test`: 11 tests passed.
- A debug Android build with the runtime plugin succeeded before the model
  artifact was added.

Review and licensing boundary:

- All accuracy results remain experimental because the machine-mapped Warsh
  audio/transcript pairs are still `verified=false` and await qualified review.
- The public source model is CC-BY-4.0 and requires attribution. The recording
  rights warning recorded on the EveryAyah Warsh manifests remains unresolved;
  do not publish or redistribute the resulting weights until those rights and
  the Quran review are cleared.

Deployment export and integration:

- Exported a one-input raw-waveform ONNX graph. Its frontend expresses NeMo's
  pre-emphasis, Hann STFT, 80-bin mel filterbank, log guard, and per-feature
  normalization using ONNX-portable real-valued operators.
- Chose a `1e-7` frontend log guard on 100 validation clips only. The untouched
  test set was not used for that choice.
- The calibrated FP32 deployment graph scored `0.1192155756207675` CER on the
  277-clip Yassin test subset and preserved `ملك يوم الدين` exactly.
- The mobile graph quantizes constant-weight MatMul/Gemm operations per-channel
  to signed INT8 while leaving convolution and the final CTC head in FP32.
- Canonical mobile ONNX size: `175830769` bytes; SHA-256:
  `797d5706c8577dee3c877f0120ce5065b6ddf901f2245d5ca1fb09cc9df03c68`.
- Canonical SentencePiece vocabulary SHA-256:
  `1ab1e51d87ec2a2a5081a147712375b97cd3f010d4bbe2b45571d0e82fcbb93a`.
- INT8 deployment CER on the untouched 277-clip test subset:
  `0.12570541760722348`; critical `ملك يوم الدين` remained exact.
- Eight-thread server-CPU RTF for that complete INT8 run: `0.019509149340766238`.
  This is not an Android device measurement.
- Trainable NeMo checkpoint SHA-256:
  `4bbfb0d8d6d9a95b905fa94f78ee6b68bc4475af618a25459c98460229bf813a`.
- The app bundle now contains the model and vocabulary. Its microphone feeds a
  bounded raw-waveform buffer and schedules non-overlapping inference every
  second once two seconds are available.

Final local verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: 12 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- ARM64 debug APK size: `257184154` bytes; SHA-256:
  `e386af2088bb2e4e85e807722bb516e68c2846ef7f152c462433a79df619958f`.
- No Android device was connected, so phone-specific memory, battery, and
  latency acceptance remains pending. The APK build and server-CPU ONNX run do
  not substitute for that measurement.

RunPod shutdown and balance:

- Stopped pod `aiqd0tihkrlddw` after checksum-verified local backups and APK
  verification; runtime status is `stopped`.
- Persistent 50 GB network volume `wgtzt1dwfa` remains attached and billable at
  `$0.005/hour`, preserving the 28 GB corpus, checkpoints, and experiment logs.
- Final available balance: `$6.9312480423`; current spend: `$0.005/hour`;
  configured spend limit: `$80`.

## 2026-08-22 — Complete Warsh Quran added to the application

Roadmap phase:

- Phase 2 — complete offline reference text and passage navigation.

Outcome:

- Generated a schema-v3 application asset from the pinned KFGQPC Warsh v0.10
  source rather than copying from a Hafs text or a generic Quran API.
- Added all 114 surahs and all 6,214 numbered ayahs in the source's
  Last-Madinan/Warsh numbering system.
- Added 77,427 lexical display/model word records with stable IDs and
  contiguous per-ayah positions.
- Preserved exact KFGQPC display tokens separately from the preliminary CTC
  normalization.
- Preserved the four-word unnumbered basmala sourced from KFGQPC Warsh 27:30;
  the UI shows it before the first ayah of each surah except At-Tawbah.
- Added a 114-surah picker, direct ayah selection, previous/next traversal
  across surah boundaries, juz/page metadata, and passage-scoped reset state.
- Live recognition now compares the microphone transcript with the selected
  ayah, which keeps tracking bounded for long surahs.
- Added a reproducible generator at
  `research/scripts/build_full_quran_asset.py` that refuses a source checksum
  mismatch and validates surah/ayah continuity before writing the asset.

Counting correction:

- An earlier log called 77,861 whitespace items “surface-word records.” That
  total included 434 standalone Quran ornaments. The generated app pack
  correctly excludes those ornaments and the 6,214 verse-number glyphs,
  yielding 77,427 lexical word records.
- Al-Baqarah contains 285 ayahs in this pinned Warsh counting source. The app
  intentionally does not replace that with the familiar 286 from the
  Hafs/Kufan numbering system.

Pinned output:

- Asset: `assets/quran/warsh/warsh_quran_v10.json`
- Asset size: `6,893,946` bytes.
- Asset SHA-256:
  `6f8883ee675e54a9a111623c3009e8af1d4168b04b4ac06166870be59078ad1d`
- Generator report: `assets/quran/warsh/warsh_quran_v10.report.json`
- Source SHA-256 remains:
  `af16278fdd34c0ef2143dd8463d31c055fd01f1b45cc500a70321bd259269a40`.

Verification:

- Full-pack parser checks schema, source checksum metadata, 114 surahs, 6,214
  ayahs, 77,427 words, contiguous numbering, basmala policy, and per-ayah word
  positions.
- Regression still requires Warsh `مَلِكِ` and rejects Hafs `مَالِكِ` in
  Al-Fatihah.
- Widget coverage verifies ayah navigation, surah selection, basmala display,
  microphone start/pause, and transcript-driven progress.
- `flutter analyze`: no issues found.
- `flutter test`: all 11 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- ARM64 debug APK size: `274,132,303` bytes; SHA-256:
  `4ebd2b6bedc7cec426220ddf1d3a2c4d21eec0b713811123fefac8abc92ecde5`.

Remaining limitation:

- The Quran extraction and the acoustic normalization remain pending qualified
  Warsh review. The model is still experimental and must not be presented as a
  religious authority.

## 2026-08-22 — Mushaf-page memorisation experience

Outcome:

- Removed the ayah dropdown; the surah picker is now the only passage selector.
- Grouped each selected surah's complete ayahs by the pinned KFGQPC page field
  and render the group as a continuous, page-like Quran surface.
- Added previous/next page buttons within the selected surah, source page and
  ayah-range labels, juz metadata, and page progress within the surah.
- Recognition now tracks all words on the current page in sequence rather than
  resetting after every ayah.
- Added an `إخفاء الآيات للحفظ` memorisation toggle. It preserves the page's
  layout while concealing unreached words, removes hidden Quran text from the
  accessibility semantics tree, and progressively reveals only words accepted
  by transcript-driven tracking.
- Ayah markers remain visible so the hidden page retains its recitation
  structure; the unnumbered basmala remains visible as a surah header.

Source-integrity decision:

- Four KFGQPC records use two-page labels (`85-86`, `317-318`, `354-355`, and
  `355-356`). The app keeps each complete ayah in one combined recitation page
  rather than inventing an unreviewed word-level page split.
- This is a mushaf-style memorisation experience based on official page
  metadata, not a claim of pixel-identical printed-page typesetting.

Verification:

- Widget coverage verifies the absence of the ayah selector, surah selection,
  page navigation, hidden-word state, transcript-driven word reveal, basmala
  behavior, and microphone start/pause.
- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 11 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Updated ARM64 debug APK size: `258,582,425` bytes; SHA-256:
  `e4ea58e7e910ef913b82daf530e215a3c78513e4043b72562b13c2b17f801b81`.

## 2026-08-22 — Model guide and conservative word reveal fix

Documentation:

- Added `MODEL_AND_APP_GUIDE.md`, written for a data engineer who is new to
  deep learning.
- It documents source/display separation, corpus construction, speaker-disjoint
  splits, transfer learning, FastConformer features, CTC, training, CER,
  partial INT8 ONNX export, live Flutter inference, deterministic tracking,
  file ownership, limitations, and recommended next improvements.

Root cause of premature next-word reveal:

- The fuzzy tracker allowed a recognized candidate to have one fewer word than
  its reference candidate. A strong two-word transcript such as `الحمد لله`
  could therefore approve a three-word reference `الحمد لله رب` and reveal the
  omitted next word.
- The search could also begin one position after the first unrevealed word,
  which made skipping that word possible.

Fix:

- Candidate reference and recognized windows must now have equal word counts.
- Search may not begin after the first unrevealed word.
- Every newly revealed word must have its own direct similarity evidence;
  one- and two-letter words require exact agreement.
- Phrase similarity remains at least 68%, new-word similarity at least 72%,
  and a single inference may advance no more than eight words.
- The explicit Warsh `ملك` versus Hafs `مالك` safeguard remains active.

Verification:

- Added a regression proving that `الحمد لله` advances exactly two words and
  does not reveal `رب`; `رب` appears only after direct evidence.
- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 12 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Corrected ARM64 debug APK size: `275,533,413` bytes; SHA-256:
  `7152191681be5242922bcdf9dd3df16f7f473af9c111e6d990662177a3ab03cc`.

## 2026-08-22 — Page-wide relocation, retry, and possible-error tracking

Evidence from phone screenshots:

- The model could produce a plausible or exact local phrase while the UI stayed
  on an earlier word. The previous tracker could not recover because it stored
  only one monotonic prefix and needed at least two words near that cursor.
- Tightening false-reveal rules fixed omitted-word advancement but increased the
  chance of a missed word leaving the cursor stuck.

Architecture change:

- Replaced the single completed-prefix integer with accepted-word and
  possible-error index sets.
- Each rolling transcript now searches all two-to-ten-word windows on the
  visible page. A continuity bonus stabilizes nearby results, but a strong
  phrase can relocate forward or backward.
- The user may begin at any unambiguous multi-word phrase on the page.
- Reciting an earlier ayah adds its accepted indexes without removing accepted
  words elsewhere, so both earlier and later recitation stay highlighted.
- Once a multi-word phrase anchors the position, one strongly matching word can
  advance the nearby cursor. This specifically prevents a correctly repeated
  isolated word from leaving the app stuck.
- Ambiguous phrases repeated on the same page are not assigned arbitrarily; the
  tracker waits for more context.

Possible wrong-word feedback:

- A substitution next to at least two directly matched context words becomes a
  candidate error.
- The same position must receive evidence in two rolling inference windows
  before the UI labels it `خطأ محتمل` and marks the position red.
- A correct retry immediately clears the error and accepts the word.
- In hiding mode the red position remains concealed, so feedback does not reveal
  the expected answer.
- This is acoustic engineering feedback, not a definitive tajwid or religious
  judgment.

Verification:

- Added tests for start-anywhere relocation, returning to an earlier phrase
  while preserving later highlights, anchored single-word recovery, repeated
  wrong-word evidence, correct retry, omitted-next-word rejection, and the
  Warsh `ملك` safeguard.
- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 15 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Updated ARM64 debug APK size: `258,591,857` bytes; SHA-256:
  `aa7322516d2d801e6c84ed10624dd64cd1df30fed21b57b8adf8dbe4a5bc43c2`.

## 2026-08-22 — Persistent live-recognition feedback

UI improvement:

- Moved the microphone/model message out of the scrollable Quran content and
  into the fixed bottom control panel.
- The live transcript, local-analysis state, and possible-error message now
  remain visible directly above the progress bar and microphone button while
  the user scrolls the Mushaf page.
- Kept the card compact with a two-line message limit so it does not obscure
  too much Quran text on smaller phones.
- Added stable widget keys and a test proving that the status card is nested
  inside the persistent bottom panel.

Verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 15 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Updated ARM64 debug APK size: `258,591,857` bytes; SHA-256:
  `7e6a63e86b6d2bc1b2c5a57302d35796245b2ed897440183432c6b3f7ead5870`.

## 2026-08-22 — Strict mistake barrier and Arabic ASR matching repair

Evidence from the second phone test:

- Correct words after a red possible-mistake position were still being marked
  accepted, which made the page appear to move past an unresolved mistake.
- Correct recitation was sometimes compared against KFGQPC spellings such as
  `ءاية`, `قضىا`, `الملايكة`, and `ءامنا` while the acoustic model emitted
  conventional spellings such as `آية`, `قضى`, `الملائكة`, and `آمنا`.
- Previous/next boundary inference and persistent accumulated error markers
  could identify the wrong position or leave several red positions visible.

Fix:

- A credible mismatch now creates one blocking word. No newly recognized word
  after that index is accepted until that exact position is corrected.
- In a phrase containing a mistake, only the directly matched prefix before the
  first mismatch is accepted; matching suffix words are ignored.
- The red marker still requires evidence in two inference windows. A transient
  one-window mismatch can decay, but a confirmed marker persists until a
  correct retry.
- Removed speculative error assignment outside the aligned candidate phrase.
- Added comparison-only Arabic canonicalization for hamza carriers, standalone
  hamza, `ة/ه`, `ى/ي`, and KFGQPC's silent `ىا` ending. Display text is unchanged.
- Added safe repair for an unambiguous CTC-missing space between two adjacent
  Quran words.
- Start-anywhere and return-to-an-earlier-ayah behavior remain available when
  there is no unresolved blocking word.

Verification:

- Added regression coverage for strict blocking, attempted skipping, correction
  release, the screenshot phrase `ءامنا بالله واشهد بانا مسلمون`, joined CTC
  words, and actual Warsh/conventional spelling pairs including `ءاية/آية`,
  `قضىا/قضى`, and `الملايكة/الملائكة`.
- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 19 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Updated ARM64 debug APK size: `275,555,536` bytes; SHA-256:
  `0168e5af7b53b58aa8126a403fd61e5bb8bc1fea25a0fdc43bdf01e91ec41594`.

## 2026-08-22 — Repeated-word retry and 3:48 recognition variants

Reported phone cases:

- A correct isolated retry of `فإن` or `إذا` could stay blocked because another
  identical word occurred within the nearby search range.
- KFGQPC comparison form `لهو` did not accept the conventional ASR form `له`.
- In 3:48 the bundled model repeatedly emitted `لكهما` for `الأكمه`, `وبرص`
  for `والأبرص`, and `وحيي` for `وأحي`; these stable acoustic-model spellings
  prevented correctly recited words from being accepted.

Fix:

- A single-word retry now tests the already known active/blocking position
  first. Nearby duplicates no longer make that correction ambiguous.
- Added a comparison-only rule for KFGQPC pronoun forms ending in the source's
  connecting `و`, while explicitly excluding the lexical word `اللهو`.
- Added a narrow audited variant set for the observed 3:48 model outputs.
- Phrase scoring can use the mean of direct per-word evidence when all mapped
  words are individually supported; the existing global thresholds and strict
  mistake barrier remain unchanged.

Verification:

- Regression tests cover both nearby instances of `فإن`, two nearby instances
  of `إذا`, `لهو/له`, and the exact observed 3:48 transcript.
- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 22 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Updated ARM64 debug APK size: `275,556,887` bytes; SHA-256:
  `c1e68a4b89cf7626549c4be17e8128a4db02a7627b23f632b20dadd9e2cbc8bb`.

## 2026-08-23 — Open-source technical report and release-rights audit

Documentation:

- Added `OPEN_SOURCE_TECHNICAL_REPORT.md`, a public-facing technical report
  covering architecture, trust boundaries, Quran/audio lineage, boundary
  reconciliation, preprocessing, model-selection history, FastConformer/CTC
  mathematics, the exact fine-tuning recipe, evaluation denominators, ONNX
  export, quantisation, mobile inference, tracker rules, privacy, limitations,
  reproducibility, and next research steps.
- Added `THIRD_PARTY_NOTICES.md` with a component-level provenance and
  redistribution matrix plus a checklist for a clean public release.
- Added prominent links and a research/release warning to `README.md`.

Release audit findings:

- The repository has no top-level code licence, so the owner must choose one
  before describing the repository as open source.
- The starting `mohammed/fastconformer-quran-ar` model card declares CC BY 4.0
  and requires attribution for an authorised derivative release.
- EveryAyah exposes the three experimental Warsh archives and their integrity
  checksums, but the audit did not find a clear recording-rights grant for the
  Abdul Basit and Ibrahim Al-Dosary material or derivative model weights.
- The QuranHub Yassin Al-Jazaery mirror declares GPL-3.0, but that separate
  mirror does not automatically resolve the complete corpus/derivative rights
  chain.
- The KFGQPC mirror documents use of its Warsh Unicode material and matching
  font but has no formal repository `LICENSE`; authoritative redistribution
  terms should be confirmed and attribution preserved.
- `flutter_onnxruntime` and ONNX Runtime use MIT licences. The installed
  `record` 7.1.1 package contains a three-clause BSD-style licence.
- Added the current `model*.onnx` path to `.gitignore`. The local app continues
  to work, but a future public source archive should omit the model until the
  rights review is complete.

Recommended first release:

- Publish original code, training methodology, schemas, checksums, and metrics
  after choosing a code licence.
- Do not publish raw recitations, the accepted NeMo checkpoint, or the current
  ONNX graph without documented permission.
- Confirm KFGQPC text/font terms, pin the missing starting-model snapshot, and
  add a full model card and `CITATION.cff` before an authorised weight release.

## 2026-08-23 — Corpus-wide Warsh نقل and fused-vocative audit

Phone evidence and linguistic cause:

- Connected Warsh recitation of `الأكمه` and `والأبرص` could be rejected while
  a Hafs-like realised hamza was accepted. The old comparison treated the
  written normalized source as acoustic truth and included one-way ASR hacks.
- KFGQPC stores `يا مريم` and `يا عيسى` as fused lexical tokens (`يامريم`,
  `ياعيسى`), while SentencePiece can emit them as two tokens.
- Warsh نقل transfers the hamza vowel and removes the hamza in connected
  performance. The source encodes this distinction, but the current graphemic
  CTC targets do not explicitly model it as a pronunciation class.

Corpus audit:

- Added `research/scripts/audit_warsh_pronunciation.py` and generated
  `research/model_data/warsh_pronunciation_audit.json` from all 77,427 lexical
  source words.
- Detected 1,301 lām al-ta'rif نقل occurrences across 220 distinct forms.
- Detected 1,794 source-derived cross-word نقل candidates across 1,123 pairs.
- Detected 347 fused vocatives across 54 forms, including five `يامريم` and
  three `ياعيسى` tokens plus the 3:54 source variant.
- Added `WARSH_PRONUNCIATION_AUDIT.md` with methodology, high-frequency risks,
  exact reported locations, limitations, and the path to every record.
- Generated audit size: `828,106` bytes; SHA-256:
  `fcda4ba45d7c78954a0cce9a485ca03650cf2eaebcc84a715b79f36a996f2494`.

Matcher fix:

- Added safe two-token-to-one-token repair when an exact fused source token
  exists on the current page. This handles `يا مريم`, `يا عيسى`, and the same
  source segmentation class without a name-specific exception.
- In connected phrase context, the exact Hafs-like normalized surfaces for
  `الأكمه` and `والأبرص` are no longer accepted.
- Retained narrow observed Warsh acoustic alternatives for those two words.
- Kept starting context separate: the rejection requires preceding word
  evidence because the documented ibtidā' faces cannot be inferred from ASR
  spelling alone.
- Added regression tests for both fused vocatives, accepted Warsh forms,
  rejected connected Hafs surfaces, and start-at-word behavior.

Verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 24 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Updated ARM64 debug APK size: `275,558,459` bytes; SHA-256:
  `8e2ac9cb8adce7c736cec182d32bf3cdadfb72ef082f42f5cee3dd1a169ffa0f`.
- Gradle emitted a future-compatibility warning for
  `flutter_onnxruntime` applying the Kotlin Gradle Plugin; it did not affect
  this build and should be reviewed before a future Flutter toolchain upgrade.

## 2026-08-23 — Pronominal small-yā recognition and full-page reader

Recognition finding and fix:

- Phone evidence showed `بِهِۦ` highlighted as a mistake while the model
  transcript correctly contained conventional Arabic `به`.
- A full corpus query found 1,006 tokens containing KFGQPC Qur'anic small yā
  U+06E6, including 298 occurrences normalised as `بهي`.
- Added `QuranWord.recognitionNormalized`, which removes the final model-only
  yā only when the immutable display form marks a third-person pronoun with
  `هِۦ`. Lexical small-yā words such as `يُحْيِۦ` remain unchanged.
- The tracker now receives that pronunciation-aware page reference. Regression
  coverage asserts `بِهِۦ -> به` and protects the lexical counterexample.

Reader redesign:

- Replaced per-surah page chunks with one ordered 608-page global Mushaf reader
  built from the source page labels across all 114 surahs.
- Source pages that cross surah boundaries now include both surah sections,
  the new-surah banner, and its unnumbered basmala when applicable.
- Added horizontal right/left page swiping while preserving vertical scrolling
  for dense pages and short screens.
- Moved hide/show, start/pause/resume, recognised-text feedback, microphone
  level, and progress into a compact persistent footer.
- Reduced normal word chrome and adapted Quran font size to page density so
  substantially more of the physical page is visible at once.

Verification before Android packaging:

- `flutter analyze`: no issues found.
- `flutter test`: all 24 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Updated ARM64 debug APK size: `275,560,805` bytes; SHA-256:
  `cf7e6afa55621ab34fe1d8041946508d49be79039be0739225816da530f47516`.

## 2026-08-23 — Tarteel-style fit reader, dark mode, and connecting letters

Small-surah/UI correction:

- Fixed the page-604 crash shown on the phone. Pages containing several short
  surahs created multiple `basmala` widgets with the same key; keys now include
  the source page and surah number.
- Added a regression that opens page 604 and verifies the three distinct
  basmalas for Al-Ikhlas, Al-Falaq, and An-Nas without a Flutter exception.
- Reduced the base Quran font and visual chrome. Pages after the first two are
  right-aligned; pages 1–2 retain centred composition.
- Default pages use fit-to-viewport layout with no vertical scroll. Raising the
  font above 100% explicitly switches the page to vertical scrolling.
- Added a compact settings sheet for 80–150% font sizing, dark mode, and session
  reset. The header, page, word states, footer, status, and surah picker all
  respond to the dark theme.
- Simplified the footer to a two-pixel progress line, compact recognised-text
  status, hide/show control, and recitation control.

Corpus-wide connecting-letter audit:

- Audited all 77,427 source words for Qur'anic small wāw U+06E5 and small yā
  U+06E6 behavior.
- Found 2,142 words containing small wāw. Of these, 2,114 have a final
  connecting wāw that conventional ASR omits; 28 lexical/internal cases such
  as `دَاوُۥدُ` are preserved.
- Found 934 pronominal `هِۦ` small-yā forms; these use the existing
  display-marker-aware omission while lexical forms such as `يُحْيِۦ` remain
  unchanged.
- The reference now maps `إِنَّهُۥ -> انه`, `عَلَيْهِمُۥ -> عليهم`, and
  `بِهِۦ -> به`. It deliberately preserves the real alif in `إِنَّهَا`.
- Corpus-count and representative-word regression assertions lock these
  boundaries.

Verification before Android packaging:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 26 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Updated ARM64 debug APK size: `275,565,239` bytes (`262.80 MiB`);
  SHA-256: `A405032DEAE6E82E71F7BA9FC5CEA903A21E5EFB41678BC75CB81369F969720D`.

## 2026-08-23 — Complete model and algorithm course

- Added `COMPLETE_MODEL_AND_ALGORITHM_COURSE.md`, a 23-section technical and
  educational guide covering the full data-to-mobile pipeline.
- Documented Quran and audio provenance, dataset exploration, speaker-disjoint
  splits, DSP frontend, SentencePiece, FastConformer, CTC mathematics, the
  exact accepted fine-tuning recipe, experiment history, evaluation,
  quantization, mobile inference, page tracking, forced alignment, testing,
  release governance, and the distinction between textual ASR feedback and
  phoneme/tajwid assessment.
- Added exercises for every major technical subject, a 12-week project-based
  curriculum, and an indexed set of 83 local/online references centered on
  primary papers and official learning material.
- Clarified that recent connecting-letter fixes are deterministic reference
  normalization, not neural-network retraining, and that student/distillation
  configs in the research tree are not the accepted FastConformer run.
- Linked the new guide from the top-level README and verified its UTF-8 content,
  headings, and Markdown link structure.

## 2026-08-23 — PDF documentation bundle

- Added `tools/render_markdown_pdfs.py`, a reproducible Markdown-to-PDF
  pipeline using headless Chromium, Mermaid SVG rendering, and the bundled
  Warsh font for Arabic/Quranic text.
- Converted the nine main project and research Markdown documents into
  individual PDFs under `docs/pdf/`.
- Created `QURAN_WARSH_DOCUMENTATION_BUNDLE.pdf`, a 99-page combined edition
  with document-level bookmarks.
- Preserved all three Mermaid architecture diagrams as scalable graphics and
  verified representative diagram, Arabic-text, table, and code-block pages by
  rendering PDF previews.
- Added `docs/pdf/manifest.json` with source names, generated filenames, page
  counts, diagram counts, sizes, and bundle metadata.

## 2026-08-23 — Direct page and hizb-division navigation

- Made the page indicator tappable and added direct physical-page entry for
  pages 1–604.
- Added offline navigation across all 60 hizbs and all 480 thumun boundaries,
  including named rubuʿ, nisf, and three-quarter positions with a surah, ayah,
  and target-page preview.
- Added `warsh_navigation_v1.json`, mapping the Warsh/Nafiʿ ayah boundaries
  from `quran-center/quran-meta` 6.0.17 onto this app's pinned KFGQPC Warsh
  v0.10 page labels. Asset SHA-256:
  `3E95A095691854D8C2B0CB09A16014161E256C641A42DFEDA9D54FC0478D111A`.
- Preserved the four KFGQPC cross-page labels such as `355-356`; they explain
  why the app has 608 render chunks while direct physical page entry remains
  correctly bounded to 604.
- Recorded the MIT metadata licence and the upstream note that Qalun
  subdivision data fills positions where separate Warsh metadata was not
  available. This metadata does not alter the Quran text and remains pending
  qualified review.

Verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 29 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- Updated ARM64 debug APK size: `275,580,537` bytes; SHA-256:
  `8FDE10193CCBF61D1EFC086ED330AED278B1A51DD39D7A6EFAAB3FB8CA6538B4`.

## 2026-08-28 — Strict progression, corpus-wide naql, and continuous reading

- Replaced permissive relocation after the initial anchor with strict forward
  continuity. A session may begin anywhere, but it can no longer jump over an
  unresolved word or passage. Earlier ayahs can still be highlighted without
  moving the live cursor backward.
- Added page-aware repair for CTC/ASR boundary mistakes such as `منمركم`,
  `تبتلان`, `كما ااتيناهم`, `فاتتك لها`, and `فابوين`.
- Added a generic connected-naql boundary rule and audited all 20,189 eligible
  hamza-initial word boundaries in the bundled 77,427-word corpus. The two
  acoustically sensitive audited words `الاكمه` and `والابرص` retain their
  narrower Warsh-vs-Hafs handling.
- Added regression coverage for `من أن تأمنه`, `الأميين`, `إذ أوى`,
  `أفإن مات`, `غزى`, `ذلك/ذلكم`, `كم آتيناهم`, `والتي يأتين الفاحشة`,
  `إني تبت الآن`, `من أمركم`, `آتت أكلها`, `فأبوا أن`, and `الربوا`.
- Added the observed 3:144 connected output `أفا مات` as a phrase-scoped
  acoustic equivalent of `أفإين مات`; the shortened `أفا` remains invalid
  outside this exact context.
- Verified the complete muqatta opening inventory for all 29 relevant surahs,
  including the two-token `حم عسق`, and mapped spoken letter names to the
  compact Mushaf tokens.
- Increased mistake confirmation from two observations to three. At the
  one-second inference cadence this adds the requested one-second guard before
  a word becomes red.
- Page swipes and direct jumps no longer stop the microphone. A generation
  guard discards stale inference produced for the old page, including the
  reported page-11 transition case.
- Added saved-page restoration, screen wakelock while listening, and explicit
  word/ayah hint buttons in memorisation mode. Unreached text stays hidden
  until the user requests one of these hints; it clears when progress advances
  or the page changes. The wakelock is released on pause, error, lifecycle
  suspension, reset, and disposal.

Verification:

- `flutter analyze`: no issues found.
- `flutter test`: all 34 tests passed.
- `flutter build apk --debug --split-per-abi --no-pub`: passed.
- ARM64 debug APK: `299,947,953` bytes (`286.05 MiB`); SHA-256:
  `5658820A7C62E1AF42FB622A71DC4E740825F3BBFAC527180EA84973B7C2160A`.

## 2026-08-28 — Full-Quran tajwid source audit

- Added `research/scripts/audit_full_tajweed.py` and scanned all 77,427 word
  tokens in the bundled KFGQPC Warsh v0.10 corpus.
- Generated `research/model_data/full_tajweed_audit.json` with 57,017
  overlapping, source-derived annotations and exact word IDs for nūn
  sākinah/tanwīn, mīm sākinah, ghunnah, qalqalah, definite lām, selected waqf,
  source-marked madd, badal, mīm al-jam, and pronoun-hāʾ candidates.
- Correctly parsed the specialized KFGQPC Warsh tanwīn glyphs, carrierless
  hamza, hamzat al-waṣl signs, and omitted sukūn used at hidden/assimilated
  boundaries. This prevents the common false classification of every initial
  alif as hamzat al-qaṭʿ.
- Confirmed that `أفإين مات` is nūn-sākinah idghām with ghunnah before mīm,
  while `مِنۢ بَعْد` is iqlāb before bāʾ.
- Added `FULL_TAJWEED_AUDIT.md`, explaining how every automatically inventoried
  rule is read and separating text-detectable sites from route-dependent Warsh
  faces and acoustic tajwid assessment.
- Added regression tests for representative examples from every main rule
  family and for a madd-badal false-positive guard.

Verification:

- `research\.venv\Scripts\python.exe -m pytest research\tests\test_full_tajweed_audit.py -q`:
  all 4 tests passed.

## 2026-08-28 — Compact runtime tajwid context and release sizing

- Added `lib/core/recognition/tajwid_context.dart`. It analyzes only the active
  page from the already-bundled KFGQPC tokens, so the 14 MB research audit is
  not added to the application package.
- The analyzer covers nūn/tanwīn, mīm sākinah, ghunnah, qalqalah, solar/lunar
  lām, source-marked madd, badal candidates, mīm al-jam, pronoun-hāʾ, hamzat
  al-waṣl boundaries, and source-encoded lām-al-taʿrīf naql.
- Added a visible `الحكم:` footer hint for the current expected textual rule.
- Passed exact boundary rules into the progress tracker. Only reviewed
  nūn-idghām, iqlāb, and mīm-idghām repairs are enabled; a regression test
  confirms that the same deletion at an ikhfāʾ boundary is rejected.
- Added a full bundled-corpus runtime scan test over 77,427 tokens plus focused
  boundary tests and widget coverage.
- Removed the redundant standalone Fātiḥah JSON from Flutter's asset bundle.
  The source file remains available for research/documentation.
- Produced an ARM64-only release build with AOT compilation, icon tree-shaking,
  and explicit removal of unused x86_64/armeabi-v7a plugin JNI libraries.
  Aggressive R8/resource shrinking was not retained because it made packaging
  the large ONNX payload unreliable and offered little benefit against the
  dominant model asset.

Verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 37 tests passed.
- `flutter build apk --release --target-platform android-arm64 --no-pub`:
  passed; the final cached packaging pass took 33.2 seconds.
- Release APK: `build/app/outputs/flutter-apk/app-release.apk`, 197,537,703
  bytes (188.39 MiB), SHA-256
  `2F4EE1855C5742162F2456EAC3DE04747ABF01B037EB41DC9A4A4FFBC3A03A07`.
- The archive contains only `arm64-v8a` native libraries. The generated 224 MB
  intermediate was reduced by removing unused plugin runtimes for x86_64 and
  32-bit ARM.
- Previous ARM64 debug APK: 299,947,953 bytes (about 286.1 MiB).
- The bundled partially INT8 ONNX model remains 175,830,769 bytes and is the
  principal irreducible size contributor without a new compression/distillation
  experiment and accuracy re-evaluation.
- The runtime layer reports text-derived context; it still does not grade madd
  timing, ghunnah resonance, makhraj, or recitational quality.

## 2026-08-28 — Offline progress and hizb-range revision plans

- Removed the visible `الحكم:` line from the reader. Tajwid context remains an
  internal, boundary-scoped recognition safeguard only.
- Added a local revision history model with versioned JSON persistence through
  SharedPreferences. Records contain only learning metrics—surah/page,
  duration, accepted words, repeated positions, hint count, difficulty, and
  completion. Audio and transcripts are never stored.
- Added a `تقدمي` dashboard with consecutive active days, total revision time,
  reviewed words, completed tests, a seven-day activity chart, and recent
  session results.
- Added persistent revision plans. The user chooses the first and last hizb,
  an easy/medium/difficult assistance level, and one to three daily tests.
- Each test rotates among the verified thumun boundaries inside the selected
  hizb range and targets one full thumun up to the next boundary. If it spans
  multiple Mushaf pages, the reader continues automatically without stopping
  the microphone or ending the score.
- Difficulty changes assistance, not the tested amount: easy exposes word and
  ayah hints, medium exposes only the next-word hint, and difficult exposes no
  hints. The strict mistake barrier remains identical in every level.
- Challenge results combine passage completion and textual matching evidence.
  The UI explicitly states that this is a memorisation indicator, not tajwid,
  makhraj, or recitation-quality grading.

Verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 41 tests passed.
- `flutter build apk --release --target-platform android-arm64 --no-pub`:
  passed in 103.3 seconds.
- Final release APK: 197,669,775 bytes (188.51 MiB), SHA-256
  `98E2B37A5C81D92C70130943CAC27C1AB62BCC40ACCBDB3B396816F35C176E75`.
- Archive audit: only `arm64-v8a` native libraries; no full tajwid research JSON
  and no duplicate standalone Fātiḥah asset.

## 2026-08-28 — Western digits and three-word test prompts

- Standardized every app-generated number on Western digits (`0`–`9`),
  including page and ayah numbers, hizb fractions, percentages, statistics,
  daily targets, timers, and page-jump guidance.
- Memorization tests now reveal only the first three words of the starting ayah
  as an opening cue. These words remain ordinary test content: displaying them
  does not mark them as recited or change the strict mistake barrier.
- Added a widget regression check proving that a challenge exposes prompts
  zero through two and never exposes a fourth prompt word.

Verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 41 tests passed.
- `flutter build apk --release --target-platform android-arm64 --no-pub`:
  passed in 94.2 seconds.
- Final release APK: 197,669,775 bytes (188.51 MiB), SHA-256
  `F439A25C74D0FA841D2B319E17A34B2A463C196393A7B3E5D8F73326DC919B17`.

## 2026-08-30 — Microphone recovery, physical pages, and strict continuity

- Added a one-time Android microphone recovery path. A transient native start
  failure now releases any stale recorder stream, waits 180 ms, and retries
  automatically. Permission denial is still reported immediately.
- Hardened native recorder cleanup so a partially-created stream is stopped
  even when startup failed before the Dart capture flag was set.
- Audited all page labels in the bundled corpus. Four ayahs had two-page range
  labels (`85-86`, `317-318`, `354-355`, and `355-356`) that created artificial
  one-ayah screens. Range labels now resolve to the physical starting page,
  producing exactly 604 reader pages and keeping direct/hizb navigation valid.
- Added the spoken/model form `واللاتي`, including the split ASR tokenization
  `و اللاتي`, as a narrow equivalent of the Warsh source token `والتي` at
  4:15 without relaxing global word similarity.
- Removed the forward-neighbour single-word fallback. A word after the active
  word can no longer be accepted while the active word is unresolved.
- Stopped mismatch evidence at its first gap, preventing a rolling transcript
  from highlighting later matches around an omitted word. Deliberately
  reciting an earlier ayah remains supported.
- Three-digit ayah markers now expand by eight pixels and use scale-down text,
  so numbers from 100 onward render completely in light and dark modes.

Verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 45 tests passed.
- Regression coverage includes page 11 while recording, one-time microphone
  recovery, all 604 canonical pages, page 85/86 merging, ayah 101 rendering,
  split `و اللاتي`, and page-82 omitted-word blocking.
- `flutter build apk --release --target-platform android-arm64 --no-pub`:
  passed in 205.9 seconds.
- Final release APK: 197,669,775 bytes (188.51 MiB), SHA-256
  `A05E189014D184E01B4C22B4B20BD0F234876B0FF9D487DC24B13E6EA533811D`.

## 2026-08-30 — Page 11 Android recorder compatibility

- Confirmed that page 11 contains no page-specific microphone or recognizer
  configuration. The failure was in the shared Android recorder startup path.
- Programmatic page and surah jumps no longer apply the same page state twice:
  a controller callback now recognizes when `_changePage` already installed
  the words and recognition tracker. This removes a startup race immediately
  after jumping directly to page 11 or another page.
- Handset recording now explicitly selects Android's microphone source and
  disables Bluetooth SCO management. The app records only from the handset,
  and this avoids an OEM startup failure observed on an older Huawei device.
- When Android rejects `startStream`, the failed native recorder ID is stopped,
  disposed, and replaced. The existing one-shot retry therefore starts a new
  `AudioRecorder` instead of retrying a poisoned native object.
- Stream errors also mark the recorder for replacement before the next start.
  Technical error type/details are written to the Flutter debug log if a new
  device-specific failure needs diagnosis.
- The microphone regression test now jumps directly to page 11, injects one
  native-start failure, and verifies that the automatic second attempt records
  successfully without showing the error banner.

Verification:

- `flutter analyze`: no issues found.
- `flutter test`: all 45 tests passed.
- `flutter build apk --release`: passed.
- Final release APK: 197,669,775 bytes (188.51 MiB), SHA-256
  `1F683507846359B67ECFDD782C57DA66B7795ED29D16B5826FD5B0293D750E2B`.

## 2026-08-30 — Huawei microphone fallback diagnostics

- The page-11 error persisted on the target Huawei phone after native-recorder
  recreation. Android debugging was not connected, so the earlier generic UI
  message did not expose the underlying `PlatformException`.
- Added a three-route Android startup sequence. Each failed attempt disposes
  the native recorder before trying the next route: handset `MIC`, then
  speech-oriented `VOICE_RECOGNITION`, then Android's `DEFAULT` source.
- The complete recovery sequence remains automatic and does not require the
  user to tap the record button repeatedly.
- If all three Android routes fail, the status card and snackbar now include a
  compact native diagnostic code/message. A screenshot can therefore identify
  whether the device rejected the AudioRecord source, buffer configuration, or
  recorder lifecycle instead of reporting every case as the same generic error.
- Updated the page-11 widget regression to inject two consecutive route
  failures and verify that the third attempt starts recording successfully.

Verification:

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub`: all 45 tests passed.
- `flutter build apk --release --target-platform android-arm64 --no-pub`:
  passed in 216.5 seconds.
- Final release APK: 197,669,775 bytes (188.51 MiB), SHA-256
  `A6BCDE9B5DF577EE7D7FCF13BE7E7C979BFE4AD1F615D5CBEA5DA4205C0F3B55`.

## 2026-08-30 — Huawei `_TypeError` audio-payload fix

- The diagnostic build exposed the actual page-11 failure as a Dart
  `_TypeError`, ruling out page data, Android permission, and a final native
  `PlatformException` as the direct cause.
- Audited the `record` Android EventChannel boundary. Its platform interface
  returned each dynamic audio event as `Uint8List` through an implicit cast.
  Some OEM Android codecs can expose the same byte array as `List<int>` (or
  `ByteData`), which terminates the stream as soon as its first chunk arrives.
- Added a small local, licensed override of `record_platform_interface` that
  explicitly normalizes `Uint8List`, `ByteData`, and validated integer lists
  into PCM bytes. Invalid payloads now produce a meaningful `StateError`
  rather than an opaque `_TypeError`.
- Removed the redundant encoder-support preflight call. Android now proceeds
  directly to the real PCM16 stream operation, whose failure path already has
  recorder replacement and MIC → VOICE_RECOGNITION → DEFAULT recovery.
- Relaxed stream error callbacks to accept a missing stack trace, preventing
  OEM/plugin error delivery differences from creating a second type failure.
- Error reporting now records and displays the failing stage (`model-init`,
  `microphone-start`, `audio-stream`, `audio-buffer`, or `model-inference`)
  together with `error.toString()`. A future screenshot will therefore retain
  the actual conversion message instead of only the `_TypeError` class name.

Verification:

- `flutter analyze`: no issues found.
- `flutter test`: all 46 tests passed.
- Regression coverage injects a `List<int>` → `Uint8List` `_TypeError` and
  verifies three recovery attempts plus the full `microphone-start` detail.
- `flutter build apk --release --target-platform android-arm64 --no-pub`:
  passed in 114.8 seconds.
- Final release APK: 197,669,775 bytes (188.51 MiB), SHA-256
  `12B0EAE5EAC4696CE17244C6DBC4E4FD8A2B6A331AC8869E342CA1A3A518DE3F`.

## 2026-08-30 — Page-11 model-inference null fix

- The payload-normalization build advanced beyond microphone capture and
  exposed the remaining failure as `model-inference / Null check operator used
  on a null value`. This confirmed that Android was delivering PCM audio and
  that the remaining crash was in Dart inference/tracking code.
- Removed an unsafe null assertion from the joined-word repair map. A joined
  token can have more than one possible split on a Quran page; after such a
  token is marked ambiguous, a later occurrence now keeps that state instead
  of force-unwrapping the stored `null` value.
- Removed unsafe ONNX session and vocabulary assertions. Initialization now
  validates local objects before publishing them, and inference reports a
  controlled `RecognitionUnavailable` error if either object is absent.
- Moved ONNX input creation into the protected inference block and made tensor
  cleanup best-effort, so a native disposal problem cannot overwrite a valid
  recognition result or surface as an unrelated microphone failure.
- Split runtime diagnostics into `model-run`, `page-tracking`, and `ui-update`,
  and included model diagnostics in the visible Arabic error message.
- Added regression tests for three conflicting joined-token decompositions and
  for the actual words bundled on physical Mushaf page 11.

Verification:

- `flutter analyze`: no issues found.
- `flutter test`: all 48 tests passed.
- `flutter build apk --release --target-platform android-arm64`: passed in
  91.3 seconds.
- Final release APK: 197,669,775 bytes (188.51 MiB), SHA-256
  `7DF97E281AD076C0844E7C025E185524D4A4F36E6A50FD712D6C179065AF872E`.

## 2026-08-30 — Persistent revision percentage by surah

- Added persistent word-level revision coverage. Each Quran word has a stable
  identifier, so repeating the same passage does not inflate the percentage.
- Added a dedicated progress page for all 114 surahs. Each row reports the
  unique revised-word percentage, for example: `تمت مراجعة 50٪`.
- Added a per-surah reset action. Resetting one surah clears only its word
  coverage and preserves the user's session history and every other surah.
- Restored accepted/highlighted words when revisiting a page and seeded the
  recitation tracker at the first word that has not yet been revised.
- Completing every word on a page during normal revision now saves the result
  and advances to the next Mushaf page automatically without stopping the
  microphone. Opening an already completed page does not trigger an automatic
  jump by itself.
- Kept memorization challenges independent from automatic revision-page
  transitions so their thumun boundaries and scoring remain unchanged.
- Serialized progress writes to prevent rapid recognition updates from being
  persisted out of order, and migrated legacy version-1 progress safely.

Verification:

- `flutter analyze`: no issues found.
- `flutter test`: all 53 tests passed.
- Tests cover persistence/migration, deduplication, per-surah reset, restored
  tracker state, auto-advance guards, and the complete progress/reset UI flow.
- `flutter build apk --release --target-platform android-arm64`: passed.
- Final release APK: 197,735,779 bytes (188.58 MiB), SHA-256
  `90C028861F2E37D734A124CF4F58BA73E7639FDACDD4E54D959CFBF8E4C4D45F`.

## 2026-08-30 — ثَبِّتْ brand identity and launcher icon

- Adopted the public brand name `ثَبِّتْ` and the subtitle `رفيق مراجعة القرآن
  برواية ورش عن نافع`.
- Created a master mark combining an open book with a gold audio waveform on
  the existing deep-green palette.
- Added the logo to the reader header, reading settings, revision-plan builder,
  progress dashboard, surah-progress screen, and challenge result.
- Updated the Android, iOS, and web display names and generated platform
  launcher icons from the same brand master.
- Kept the Android application ID and iOS bundle identifier unchanged so the
  new brand does not break app upgrades or Play Store identity.
- Optimized the bundled in-app logo from 1,005,376 to 189,158 bytes after
  generating the full-resolution platform icons.
- Produced a revised 4:5 Facebook advertisement under
  `marketing/thabbit-facebook-ad-v3.png`: the phone uses hidden-word
  placeholders, contains no visible Quran verse, has no OS status bar, and
  carries the `ثَبِّتْ` name.

Verification:

- `flutter analyze`: no issues found.
- `flutter test`: all 53 tests passed, including the branded reader-header
  regression.
- `flutter build apk --release --target-platform android-arm64`: passed.
- Final release APK: 198,100,923 bytes (188.92 MiB), SHA-256
  `D16F6DFFE1CC7EAA4F7E7253538F6FAEA8D3F44B74C2F8E22E2785CD590CE9EE`.
