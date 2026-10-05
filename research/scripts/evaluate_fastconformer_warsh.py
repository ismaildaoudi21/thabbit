#!/usr/bin/env python3
"""Evaluate a NeMo FastConformer checkpoint against an ordered manifest."""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path

import torch

from finetune_fastconformer_warsh import edit_distance


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--batch-size", type=int, default=8)
    args = parser.parse_args()

    import nemo.collections.asr as nemo_asr

    rows = [json.loads(line) for line in args.manifest.read_text(encoding="utf-8").splitlines()]
    paths = [row["audio_filepath"] for row in rows]
    device = torch.device("cuda")
    model = nemo_asr.models.ASRModel.restore_from(str(args.model.resolve()), map_location=device)
    model.change_decoding_strategy(decoder_type="ctc")
    model.eval()
    started = time.perf_counter()
    with torch.inference_mode():
        hypotheses = model.transcribe(paths, batch_size=args.batch_size, verbose=True)
    elapsed = time.perf_counter() - started

    errors = 0
    characters = 0
    results = []
    for row, hypothesis in zip(rows, hypotheses, strict=True):
        prediction = hypothesis.text if hasattr(hypothesis, "text") else str(hypothesis)
        reference = row["text"]
        distance = edit_distance(reference, prediction)
        errors += distance
        characters += len(reference)
        results.append(
            {
                "id": row.get("sample_id"),
                "duration_seconds": row["duration"],
                "reference": reference,
                "prediction": prediction,
                "character_errors": distance,
                "reference_characters": len(reference),
            }
        )
    audio_seconds = sum(float(row["duration"]) for row in rows)
    report = {
        "model": str(args.model.resolve()),
        "manifest": str(args.manifest.resolve()),
        "records": len(rows),
        "audio_hours": audio_seconds / 3600,
        "character_errors": errors,
        "reference_characters": characters,
        "character_error_rate": errors / max(characters, 1),
        "elapsed_seconds": elapsed,
        "gpu_realtime_factor": elapsed / max(audio_seconds, 1e-9),
        "status": "experimental_unverified_evaluation",
        "results": results,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(json.dumps({k: v for k, v in report.items() if k != "results"}, indent=2))
    for result in results:
        if result["id"] == "warsh-yassin-al-jazaery-001-004":
            print(json.dumps({"critical_warsh_check": result}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
