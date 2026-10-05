# Warsh CTC acoustic-model baseline

This directory contains the complete code path for preparing data, fine-tuning an acoustic CTC checkpoint, measuring held-out character error rate, producing frame-level emissions for the existing forced aligner, and exporting a numerically checked ONNX model.

The research source package does **not** publish recordings or trained weights.
This local workspace may contain ignored research artifacts and the Flutter app
currently has a local ONNX bundle for testing; neither should be included in a
public source release until the rights review in
[`../THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md) is complete. A valid
model requires licensed, verified Warsh audio and meaningful speaker-disjoint
splits. The example manifest intentionally has `verified: false`, so it cannot
accidentally start a real training run.

## Fetch the three-reciter Al-Fatihah audit corpus

The project has a reproducible importer for the live Alfurqan/EveryAyah Warsh
catalog. It downloads seven Al-Fatihah source files for Abdul Basit, Ibrahim
Al-Dosary, and Yassin Al-Jazaery, records a SHA-256 for every MP3, and creates
speaker-disjoint train/validation/test rows:

```sh
python -m ctc_model.fetch_warsh \
  --quran-pack ../assets/quran/warsh/al_fatiha.json \
  --output-dir model_data/warsh_fatiha_audit
```

Outputs:

- `audio/<reciter>/001001.mp3` through `001007.mp3`.
- `manifest.audit.jsonl`, containing exact source URLs and checksums.
- `source_report.json`, containing the source and numbering warnings.

The three directories have different boundaries. Abdul Basit's files use native
Warsh ayahs 1-7. Ibrahim and Yassin use file 1 for the basmala, files 2-6 for
Warsh ayahs 1-5, and file 7 for Warsh ayahs 6-7 combined. The importer stores
that mapping per reciter instead of joining on filename alone.

The generated rows deliberately have `verified: false`; the strict training
loader will reject them until every audio/transcript pair has been listened to
and approved. Do not edit that field in place. Preserve the audit manifest and
create a separate reviewed `manifest.jsonl` with the review record.

This importer is intentionally limited to Al-Fatihah. Kufi counting has 6,236
ayahs while the pinned Last-Madinan KFGQPC Warsh text has 6,214, and the live
directories already disagree in Al-Fatihah. Extending the importer requires a
reviewed source-specific mapping; joining by raw ayah number is prohibited.

For a reproducible machine diagnostic, run the pinned Arabic base checkpoint:

```sh
python -m ctc_model.audit_base_model \
  --manifest model_data/warsh_fatiha_audit/manifest.audit.jsonl \
  --output model_data/warsh_fatiha_audit/base_model_audit.json
```

This saves every greedy prediction and both raw and loose-comparison CER. It is
useful for catching shifted boundaries, but it never changes `verified` and is
not a substitute for qualified listening review.

## Baseline choice

The research baseline adapts `jonatasgrosman/wav2vec2-large-xlsr-53-arabic` at pinned revision `3a200094b44306af86f8732637089706f0277293`. It is an Apache-2.0 Arabic CTC checkpoint that expects 16 kHz audio. The code replaces its output projection with this project's versioned character vocabulary and fine-tunes it on reviewed Warsh transcripts.

This checkpoint is large and non-streaming. It is for proving accuracy and alignment on a computer. It is not the final mobile model. If the baseline works, use its measured results to guide distillation or a small chunk-streaming Conformer.

Wav2Vec2 consumes normalized float waveform samples; its convolutional feature encoder is inside the model. Do not add an 80-bin log-Mel frontend to this checkpoint.

## Environment

Use a machine with an NVIDIA GPU and enough storage for a checkpoint larger than 1 GB. From `research/`:

```sh
python -m venv .venv
.venv/Scripts/activate
python -m pip install --upgrade pip
```

For GPU training, first use PyTorch's official installation selector to install the build matching the machine's CUDA version. Then install the project dependencies; an already compatible PyTorch installation will be retained:

```sh
python -m pip install -e ".[dev,model,export]"
```

Linux/macOS activation is `source .venv/bin/activate`. CPU training is technically possible with `"precision": "fp32"`, but is not a practical recommendation for this baseline.

## Dataset manifest

Copy `model_data/manifest.example.jsonl` to `model_data/manifest.jsonl` and replace every placeholder. Each JSON line is one complete audio/transcript pair:

```json
{
  "id": "reciter-a-fatiha-001",
  "audio": "audio/reciter-a-fatiha-001.wav",
  "text": "بسم الله الرحمن الرحيم",
  "split": "train",
  "reciter_id": "reciter-a",
  "qiraat": "warsh-an-nafi",
  "license": "documented-license-id",
  "verified": true,
  "source": "source URL or internal consent record"
}
```

Rules enforced by code:

- `qiraat` is exactly `warsh-an-nafi`.
- `verified` is exactly `true` after qualified review.
- IDs are unique and audio files exist.
- Train, validation, and test all exist.
- A reciter cannot appear in more than one split.
- The transcript is the approved **model text**, not automatically derived from rendered Mushaf text.
- Unicode is NFC-normalized and whitespace is canonicalized; Quranic characters are not silently stripped or rewritten.

For CTC training, full word timestamps are optional. For alignment evaluation, create human-reviewed word boundaries separately.

## 1. Validate data and build artifacts

From `research/`:

```sh
python -m ctc_model.prepare --manifest model_data/manifest.jsonl --output-dir artifacts/prepared --quran-pack ../assets/quran/warsh/al_fatiha.json
```

This creates:

- `vocab.json`: character-to-ID mapping, with `<pad>` as CTC blank ID 0.
- `dataset_report.json`: split, reciter, license, and vocabulary counts.
- `reference.json`: explicit Al-Fatihah word/token spans for the existing aligner.

Never use `--skip-audio-existence-check` for an experiment; it exists only for manifest/schema development.

## 2. Train

Review `config/train.example.json`, copy it to `config/train.json`, then run:

```sh
python -m ctc_model.train --config config/train.json
```

The loop uses dynamic waveform/label padding, AdamW, warmup plus linear decay, gradient accumulation, gradient clipping, optional frozen convolutional features, gradient checkpointing, mixed precision, validation CER, early stopping, and final held-out test evaluation.

Important outputs under the configured artifact directory:

- `metrics.jsonl`: one record per epoch.
- `final_metrics.json`: best validation CER and untouched test CER.
- `best/`: safetensors checkpoint, processor, vocabulary, and model manifest.
- `best/model_manifest.json`: base revision, checksum, audio contract, vocabulary, blank ID, emission stride, and accuracy status.

Do not tune settings after looking at the test result. Make choices using validation data, then run the test set once for the selected experiment.

## 3. Produce emissions and forced alignment

For one complete Al-Fatihah WAV:

```sh
python -m ctc_model.infer --model artifacts/warsh-ctc-baseline-v1/best --audio model_data/evaluation/example.wav --output artifacts/example-emissions.npz --reference artifacts/prepared/reference.json --alignment-output artifacts/example-alignment.json
```

The `.npz` contains `log_probabilities` shaped `emission frames × vocabulary size`. The adjacent JSON records the exact frame shift and greedy diagnostic text. The optional alignment output is generated by the tested CTC Viterbi implementation in `ctc_alignment`.

## 4. Export ONNX

```sh
python -m ctc_model.export_onnx --model artifacts/warsh-ctc-baseline-v1/best --output-dir artifacts/warsh-ctc-baseline-v1/onnx
```

The exporter checks ONNX structure, runs PyTorch and ONNX Runtime on the same deterministic waveform, and rejects FP32 parity outside the configured tolerance.

Optional experimental dynamic quantization:

```sh
python -m ctc_model.export_onnx --model artifacts/warsh-ctc-baseline-v1/best --output-dir artifacts/warsh-ctc-baseline-v1/onnx-int8 --quantize-int8
```

An INT8 export is not accepted for the app until the full held-out alignment suite is rerun and mobile size, latency, memory, and accuracy are measured.

## What is still required after training

This baseline processes a complete waveform and is too large for the intended mobile UX. Production still needs:

1. Word-boundary and tracking metrics on held-out Warsh reciters—not CER alone.
2. Streaming/chunked inference without future audio.
3. An online constrained aligner with repeat, pause, skip, and restart recovery.
4. Distillation or a small streaming model if the baseline misses mobile targets.
5. Python-versus-mobile waveform preprocessing and logit parity tests.
6. ONNX Runtime mobile integration behind the Flutter acoustic-model interface.
7. Real-device p50/p95 latency, memory, battery, and accuracy measurements.

No script in this package turns unlicensed or unreviewed audio into acceptable training data, and no metric is a scholarly judgment about Tajweed correctness.
