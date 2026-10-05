"""Evaluate an exported ONNX CTC model on one manifest split."""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path
from typing import Sequence

import numpy as np

from .audio import SAMPLE_RATE_HZ, load_audio
from .normalization import canonicalize_transcript
from .vocabulary import CtcVocabulary


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="warsh-ctc-evaluate-onnx")
    parser.add_argument("--model", required=True, type=Path)
    parser.add_argument("--vocabulary", required=True, type=Path)
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--split", choices=("train", "validation", "test"), default="test")
    parser.add_argument("--max-seconds", type=float)
    parser.add_argument("--limit", type=int)
    parser.add_argument("--output", required=True, type=Path)
    return parser


def _normalize_waveform(waveform: np.ndarray) -> np.ndarray:
    variance = float(np.var(waveform))
    return np.ascontiguousarray(
        (waveform - float(np.mean(waveform))) / np.sqrt(variance + 1e-7),
        dtype=np.float32,
    )


def evaluate(
    model_path: Path,
    vocabulary_path: Path,
    manifest_path: Path,
    *,
    split: str,
    output: Path,
    max_seconds: float | None = None,
    limit: int | None = None,
) -> dict[str, object]:
    import onnxruntime as ort
    from jiwer import cer

    source = manifest_path.resolve()
    rows = [
        json.loads(line)
        for line in source.read_text(encoding="utf-8-sig").splitlines()
        if line.strip()
    ]
    rows = [row for row in rows if row.get("split") == split]
    if max_seconds is not None:
        if max_seconds <= 0:
            raise ValueError("max-seconds must be positive")
        rows = [
            row
            for row in rows
            if isinstance(row.get("audio_preprocess"), dict)
            and float(row["audio_preprocess"].get("duration_seconds", float("inf")))
            <= max_seconds
        ]
    if limit is not None:
        if limit <= 0:
            raise ValueError("limit must be positive")
        rows = rows[:limit]
    if not rows:
        raise ValueError(f"manifest contains no {split} rows")
    vocabulary = CtcVocabulary.load(vocabulary_path)
    session = ort.InferenceSession(
        str(model_path.resolve()),
        providers=["CPUExecutionProvider"],
    )
    output_name = session.get_outputs()[0].name
    predictions: list[str] = []
    references: list[str] = []
    details: list[dict[str, object]] = []
    audio_seconds = 0.0
    started = time.perf_counter()
    for index, row in enumerate(rows, 1):
        audio = Path(str(row["audio"]))
        if not audio.is_absolute():
            audio = (source.parent / audio).resolve()
        waveform = load_audio(audio)
        audio_seconds += waveform.size / SAMPLE_RATE_HZ
        normalized = _normalize_waveform(waveform)
        logits = session.run(
            [output_name],
            {"input_values": normalized[None, :]},
        )[0]
        token_ids = np.argmax(logits[0], axis=-1).tolist()
        prediction = canonicalize_transcript(vocabulary.decode_ctc(token_ids))
        reference = canonicalize_transcript(str(row["text"]))
        predictions.append(prediction)
        references.append(reference)
        details.append(
            {
                "id": row["id"],
                "duration_seconds": round(waveform.size / SAMPLE_RATE_HZ, 4),
                "reference": reference,
                "prediction": prediction,
                "cer": float(cer(reference, prediction)),
            }
        )
        if index % 25 == 0:
            print(f"Evaluated {index}/{len(rows)}", flush=True)
    elapsed = time.perf_counter() - started
    report: dict[str, object] = {
        "schema_version": 1,
        "model": str(model_path.resolve()),
        "model_bytes": model_path.resolve().stat().st_size,
        "manifest": str(source),
        "split": split,
        "max_audio_seconds_filter": max_seconds,
        "limit": limit,
        "records": len(rows),
        "audio_hours": audio_seconds / 3600,
        "character_error_rate": float(cer(references, predictions)),
        "elapsed_seconds": elapsed,
        "realtime_factor": elapsed / audio_seconds,
        "verified_records": sum(row.get("verified") is True for row in rows),
        "status": "experimental_unverified_evaluation",
        "results": details,
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return report


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        report = evaluate(
            arguments.model,
            arguments.vocabulary,
            arguments.manifest,
            split=arguments.split,
            output=arguments.output,
            max_seconds=arguments.max_seconds,
            limit=arguments.limit,
        )
    except (OSError, RuntimeError, ValueError) as error:
        parser.error(str(error))
    print(
        json.dumps(
            {key: value for key, value in report.items() if key != "results"},
            ensure_ascii=False,
            indent=2,
        )
    )
    return 0


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
