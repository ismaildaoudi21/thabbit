"""Evaluate rolling-window ONNX CTC inference on a held-out manifest."""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path
from typing import Sequence

import numpy as np

from .audio import SAMPLE_RATE_HZ, load_audio
from .evaluate_onnx import _normalize_waveform
from .normalization import canonicalize_transcript
from .streaming import merge_word_hypotheses, window_starts
from .vocabulary import CtcVocabulary


def evaluate_streaming(
    model_path: Path,
    vocabulary_path: Path,
    manifest_path: Path,
    *,
    split: str,
    output: Path,
    window_seconds: float,
    hop_seconds: float,
    limit: int | None = None,
) -> dict[str, object]:
    import onnxruntime as ort
    from jiwer import cer

    if window_seconds <= 0 or hop_seconds <= 0 or hop_seconds > window_seconds:
        raise ValueError("Window/hop values must satisfy 0 < hop <= window.")
    source = manifest_path.resolve()
    rows = [
        json.loads(line)
        for line in source.read_text(encoding="utf-8-sig").splitlines()
        if line.strip()
    ]
    rows = [row for row in rows if row.get("split") == split]
    if limit is not None:
        if limit <= 0:
            raise ValueError("limit must be positive")
        rows = rows[:limit]
    if not rows:
        raise ValueError(f"manifest contains no {split} rows")

    vocabulary = CtcVocabulary.load(vocabulary_path)
    session = ort.InferenceSession(
        str(model_path.resolve()), providers=["CPUExecutionProvider"]
    )
    output_name = session.get_outputs()[0].name
    window_samples = round(window_seconds * SAMPLE_RATE_HZ)
    hop_samples = round(hop_seconds * SAMPLE_RATE_HZ)
    predictions: list[str] = []
    references: list[str] = []
    details: list[dict[str, object]] = []
    total_audio_seconds = 0.0
    inference_window_seconds = 0.0
    started = time.perf_counter()
    for index, row in enumerate(rows, 1):
        audio = Path(str(row["audio"]))
        if not audio.is_absolute():
            audio = (source.parent / audio).resolve()
        waveform = load_audio(audio)
        total_audio_seconds += waveform.size / SAMPLE_RATE_HZ
        merged = ""
        starts = window_starts(waveform.size, window_samples, hop_samples)
        window_predictions: list[str] = []
        for start in starts:
            window = waveform[start : min(start + window_samples, waveform.size)]
            inference_window_seconds += window.size / SAMPLE_RATE_HZ
            logits = session.run(
                [output_name],
                {"input_values": _normalize_waveform(window)[None, :]},
            )[0]
            token_ids = np.argmax(logits[0], axis=-1).tolist()
            prediction = canonicalize_transcript(vocabulary.decode_ctc(token_ids))
            window_predictions.append(prediction)
            merged = merge_word_hypotheses(merged, prediction)
        reference = canonicalize_transcript(str(row["text"]))
        merged = canonicalize_transcript(merged)
        predictions.append(merged)
        references.append(reference)
        details.append(
            {
                "id": row["id"],
                "duration_seconds": round(waveform.size / SAMPLE_RATE_HZ, 4),
                "window_count": len(starts),
                "reference": reference,
                "prediction": merged,
                "cer": float(cer(reference, merged)),
                "window_predictions": window_predictions,
            }
        )
        if index % 25 == 0:
            print(f"Evaluated {index}/{len(rows)}", flush=True)
    elapsed = time.perf_counter() - started
    report: dict[str, object] = {
        "schema_version": 1,
        "status": "experimental_unverified_windowed_evaluation",
        "model": str(model_path.resolve()),
        "model_bytes": model_path.resolve().stat().st_size,
        "manifest": str(source),
        "split": split,
        "records": len(rows),
        "window_seconds": window_seconds,
        "hop_seconds": hop_seconds,
        "audio_hours": total_audio_seconds / 3600,
        "inference_window_hours": inference_window_seconds / 3600,
        "character_error_rate": float(cer(references, predictions)),
        "elapsed_seconds": elapsed,
        "compute_realtime_factor": elapsed / inference_window_seconds,
        "end_to_end_realtime_factor": elapsed / total_audio_seconds,
        "verified_records": sum(row.get("verified") is True for row in rows),
        "results": details,
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return report


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="warsh-ctc-evaluate-streaming-onnx")
    parser.add_argument("--model", required=True, type=Path)
    parser.add_argument("--vocabulary", required=True, type=Path)
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument(
        "--split", choices=("train", "validation", "test"), default="test"
    )
    parser.add_argument("--window-seconds", type=float, default=6.0)
    parser.add_argument("--hop-seconds", type=float, default=2.0)
    parser.add_argument("--limit", type=int)
    parser.add_argument("--output", required=True, type=Path)
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        report = evaluate_streaming(
            arguments.model,
            arguments.vocabulary,
            arguments.manifest,
            split=arguments.split,
            output=arguments.output,
            window_seconds=arguments.window_seconds,
            hop_seconds=arguments.hop_seconds,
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
