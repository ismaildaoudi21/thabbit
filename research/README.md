# Offline CTC forced alignment

This package implements Phase 1's first algorithmic increment: model-independent Viterbi alignment of saved CTC acoustic emissions against one known reference sequence. It does not download a model, process audio, or integrate a mobile runtime.

## Install

From `research/`:

```sh
python -m pip install -e ".[dev]"
pytest
```

The only runtime dependency is NumPy. The implementation is independent of PyTorch, TensorFlow, ONNX Runtime, and the eventual acoustic-model vocabulary.

## Mathematical contract

Input emissions are a matrix shaped:

```text
acoustic frames × vocabulary size
```

Each value is a log probability and must be non-positive. Negative infinity may represent an impossible emission. Given target tokens `y = [y1, ..., yU]` and blank ID `b`, the algorithm constructs:

```text
[b, y1, b, y2, b, ..., yU, b]
```

For every frame and expanded state, Viterbi dynamic programming retains the best predecessor among:

1. Remaining at the current state.
2. Advancing by one state.
3. Skipping over an intervening blank when entering a non-blank token that differs from the preceding target token.

Rule 3 is disabled for equal adjacent target tokens. Consequently, target `[a, a]` requires a path such as `[a, blank, a]`; `[a, a]` alone is not a valid complete CTC alignment.

The search must finish at either the final target token or the trailing blank. Backtracking returns the best frame-level state path, token spans, total path score, and optional word spans.

## Python API

```python
import numpy as np

from ctc_alignment import WordTokenSpan, ctc_viterbi_align

log_probabilities = np.load("emissions.npy")
result = ctc_viterbi_align(
    log_probabilities,
    target_tokens=[12, 8, 4],
    blank_token_id=0,
    word_token_spans=[
        WordTokenSpan("word-1", 0, 2, "display word"),
        WordTokenSpan("word-2", 2, 3, "next word"),
    ],
)

print(result.total_log_score)
print(result.token_spans)
print(result.word_spans)
```

Intervals are half-open: `start_frame` is included and `end_frame` is excluded. Word token intervals use the same convention.

## CLI

```sh
ctc-align \
  --emissions emissions.npy \
  --reference reference.json \
  --output alignment.json \
  --frame-shift-ms 20 \
  --pretty
```

The module form is equivalent:

```sh
python -m ctc_alignment --emissions emissions.npy --reference reference.json --output alignment.json
```

Emissions may be:

- A `.npy` matrix.
- A `.npz` archive with a `log_probabilities` array.
- A `.npz` archive containing exactly one array.

## Reference JSON

```json
{
  "schema_version": 1,
  "blank_token_id": 0,
  "vocabulary": ["<blank>", "a", "b", "c"],
  "words": [
    {"id": "word-1", "display": "ab", "normalized": "ab"},
    {"id": "word-2", "display": "c", "tokens": [3]}
  ]
}
```

Production reference files should use explicit `tokens`. The `normalized` shortcut tokenizes by Unicode code point and exists only for a character-level baseline. It is not a Warsh pronunciation model and must not be used to reconstruct display text.

`vocabulary` can alternatively be an object mapping token strings to integer IDs. An optional `word_separator_token` may be a vocabulary string or integer ID; when present, it is appended to each non-final word's token interval.

## Output and score semantics

The JSON output contains:

- Complete path log score and geometric-mean frame probability.
- Expanded-state and vocabulary-label path for every acoustic frame.
- Per-target-token frame spans and emission-only scores.
- Per-word frame spans and sums over its token-state emissions.
- Millisecond boundaries when `--frame-shift-ms` is supplied.

These probabilities are diagnostics, not calibrated user confidence. Blank frames between token states are included in the total path score but excluded from per-token and per-word token scores.

## Complexity and limitations

- Time complexity: `O(T × U)`, where `T` is acoustic frames and `U` is target tokens.
- Backtrace memory: `O(T × U)`.
- This is offline forced alignment and reads the entire emission matrix.
- It assumes the complete target was recited in order.
- It does not yet model omissions, restarts, repetitions, silence/VAD, or an online search window.
- It does not calculate model emissions or define the production Warsh vocabulary.
- Scores are only comparable when model, feature extraction, vocabulary, and reference versions are identical.

Those limitations are deliberate. This package proves the CTC transition math before streaming, stabilization, and mobile integration are attempted.

## Acoustic-model pipeline

The `ctc_model` package now provides the complete research baseline around this aligner:

- Licensed/verified Warsh JSONL manifest validation.
- Speaker-disjoint split enforcement.
- Versioned character vocabulary and explicit Quran word-token reference generation.
- Arabic Wav2Vec2/XLSR CTC fine-tuning and held-out CER evaluation.
- Frame-level emission generation and direct forced alignment.
- Validated ONNX export with optional experimental dynamic INT8 quantization.
- Compact-student initialization from evenly spaced teacher encoder blocks.
- Optional frame-level teacher-logit distillation during CTC fine-tuning.
- Rolling-window ONNX evaluation matching the mobile six-second audio buffer.

Key commands for the mobile experiment:

```sh
warsh-ctc-init-student --teacher path/to/teacher --student-layers 6 --output-dir path/to/student
warsh-ctc-train --config config/runpod.mobile-base-student-v1.json
warsh-ctc-export --model path/to/best --output-dir path/to/onnx --quantize-int8
warsh-ctc-evaluate-streaming-onnx --model path/to/model.int8.onnx \
  --vocabulary path/to/vocab.json --manifest path/to/manifest.jsonl \
  --window-seconds 6 --hop-seconds 2 --output path/to/report.json
```

The mobile candidate remains experimental when trained from rows marked
`verified=false`; distillation and low CER do not replace qualified Warsh review.

See [`MODEL_TRAINING.md`](MODEL_TRAINING.md) for the data schema, environment,
commands, outputs, and remaining streaming/mobile gates. The research source
package intentionally publishes neither audio nor trained weights. A local
workspace can contain ignored artifacts and a test ONNX app bundle; consult
[`../THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md) before preparing a
public source archive.

The model package also includes `python -m ctc_model.fetch_warsh`, a fail-closed
Al-Fatihah importer for the three live Alfurqan/EveryAyah Warsh reciters. It
downloads and hashes 21 recordings, applies reciter-specific verse boundaries,
and keeps them in an unreviewed audit manifest until each audio/text pairing is
approved. The companion `ctc_model.audit_base_model` command runs the pinned
Arabic checkpoint as a non-approving diagnostic. See
[`MODEL_TRAINING.md`](MODEL_TRAINING.md#fetch-the-three-reciter-al-fatihah-audit-corpus).
