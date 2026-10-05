"""Run the pinned Arabic base CTC model over an unreviewed audit manifest.

This command is diagnostic only. It never changes ``verified`` and its greedy
predictions are not a substitute for qualified audio/transcript review.
"""

from __future__ import annotations

import argparse
import json
import unicodedata
from datetime import date
from pathlib import Path
from typing import Sequence

from .audio import SAMPLE_RATE_HZ, load_audio
from .normalization import canonicalize_transcript

DEFAULT_MODEL = "jonatasgrosman/wav2vec2-large-xlsr-53-arabic"
DEFAULT_REVISION = "3a200094b44306af86f8732637089706f0277293"


def comparison_normalize(text: str) -> str:
    """Make a loose Arabic comparison without changing stored transcripts."""

    decomposed = unicodedata.normalize("NFD", canonicalize_transcript(text))
    without_marks = "".join(
        character
        for character in decomposed
        if unicodedata.category(character) != "Mn" and character != "ـ"
    )
    translated = without_marks.translate(
        str.maketrans({"أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا", "ى": "ي"})
    )
    return canonicalize_transcript(unicodedata.normalize("NFC", translated))


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="warsh-ctc-audit-base",
        description="Greedy-decode an audit manifest with the pinned Arabic CTC base model.",
    )
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--model", default=DEFAULT_MODEL)
    parser.add_argument("--revision", default=DEFAULT_REVISION)
    parser.add_argument("--device", choices=("auto", "cpu", "cuda"), default="auto")
    parser.add_argument("--limit", type=int)
    return parser


def _load_rows(path: Path) -> list[dict[str, object]]:
    rows: list[dict[str, object]] = []
    for line_number, line in enumerate(
        path.read_text(encoding="utf-8-sig").splitlines(), start=1
    ):
        if not line.strip():
            continue
        raw = json.loads(line)
        if not isinstance(raw, dict):
            raise ValueError(f"Manifest line {line_number} must be an object.")
        for key in ("id", "audio", "text"):
            if not isinstance(raw.get(key), str) or not str(raw[key]).strip():
                raise ValueError(f"Manifest line {line_number} needs string {key!r}.")
        rows.append(raw)
    if not rows:
        raise ValueError("Manifest contains no records.")
    return rows


def _select_device(requested: str, torch: object) -> str:
    if requested == "auto":
        return "cuda" if torch.cuda.is_available() else "cpu"
    if requested == "cuda" and not torch.cuda.is_available():
        raise ValueError("--device cuda was requested but CUDA is unavailable.")
    return requested


def main(argv: Sequence[str] | None = None) -> int:
    arguments = build_parser().parse_args(argv)
    if arguments.limit is not None and arguments.limit < 1:
        raise SystemExit("--limit must be at least 1")

    import torch
    from jiwer import cer
    from transformers import AutoModelForCTC, AutoProcessor

    manifest_path = arguments.manifest.resolve()
    rows = _load_rows(manifest_path)
    if arguments.limit is not None:
        rows = rows[: arguments.limit]
    device = _select_device(arguments.device, torch)

    print(
        f"Loading {arguments.model}@{arguments.revision} on {device}",
        flush=True,
    )
    processor = AutoProcessor.from_pretrained(
        arguments.model,
        revision=arguments.revision,
    )
    model = AutoModelForCTC.from_pretrained(
        arguments.model,
        revision=arguments.revision,
    ).to(device)
    model.eval()

    results: list[dict[str, object]] = []
    for index, row in enumerate(rows, start=1):
        audio_path = Path(str(row["audio"]))
        if not audio_path.is_absolute():
            audio_path = (manifest_path.parent / audio_path).resolve()
        waveform = load_audio(audio_path)
        inputs = processor(
            waveform,
            sampling_rate=SAMPLE_RATE_HZ,
            return_tensors="pt",
        )
        input_values = inputs.input_values.to(device)
        attention_mask = getattr(inputs, "attention_mask", None)
        if attention_mask is not None:
            attention_mask = attention_mask.to(device)
        with torch.inference_mode():
            logits = model(
                input_values=input_values,
                attention_mask=attention_mask,
            ).logits
        token_ids = torch.argmax(logits, dim=-1)
        prediction = canonicalize_transcript(processor.batch_decode(token_ids)[0])
        reference = canonicalize_transcript(str(row["text"]))
        item = {
            "id": row["id"],
            "audio": str(audio_path),
            "duration_seconds": round(len(waveform) / SAMPLE_RATE_HZ, 3),
            "reference": reference,
            "greedy_prediction": prediction,
            "raw_character_error_rate": round(float(cer(reference, prediction)), 6),
            "comparison_character_error_rate": round(
                float(cer(comparison_normalize(reference), comparison_normalize(prediction))),
                6,
            ),
        }
        results.append(item)
        print(
            f"[{index}/{len(rows)}] {row['id']}: "
            f"comparison_CER={item['comparison_character_error_rate']}",
            flush=True,
        )

    report = {
        "schema_version": 1,
        "created_on": date.today().isoformat(),
        "purpose": "diagnostic_only_not_transcript_approval",
        "comparison_normalization": (
            "NFC, remove Arabic combining marks/tatweel, fold hamzated alif and "
            "alif maqsura; stored references and predictions remain unchanged"
        ),
        "model": arguments.model,
        "model_revision": arguments.revision,
        "device": device,
        "manifest": str(manifest_path),
        "records": len(results),
        "results": results,
    }
    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    arguments.output.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"Wrote {arguments.output.resolve()}", flush=True)
    return 0


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
