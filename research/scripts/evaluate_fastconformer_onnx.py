#!/usr/bin/env python3
"""Evaluate the raw-waveform FastConformer ONNX export."""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path

import numpy as np
import soundfile as sf

from finetune_fastconformer_warsh import edit_distance


def decode(token_ids: np.ndarray, tokens: list[str], blank_id: int) -> str:
    pieces = []
    previous = None
    for value in token_ids.tolist():
        token_id = int(value)
        if token_id != previous and token_id != blank_id and token_id != 0:
            pieces.append(tokens[token_id])
        previous = token_id
    return " ".join("".join(pieces).replace("▁", " ").split())


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--vocabulary", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--limit", type=int)
    args = parser.parse_args()

    import onnxruntime as ort

    vocabulary = json.loads(args.vocabulary.read_text(encoding="utf-8"))
    tokens = vocabulary["tokens"]
    blank_id = int(vocabulary["blank_id"])
    rows = [json.loads(line) for line in args.manifest.read_text(encoding="utf-8").splitlines()]
    if args.limit is not None:
        rows = rows[: args.limit]
    options = ort.SessionOptions()
    options.intra_op_num_threads = 8
    options.inter_op_num_threads = 1
    session = ort.InferenceSession(
        str(args.model.resolve()), options, providers=["CPUExecutionProvider"]
    )
    if len(session.get_inputs()) != 1 or len(session.get_outputs()) != 1:
        raise RuntimeError("expected one ONNX input and one output")
    input_name = session.get_inputs()[0].name
    output_name = session.get_outputs()[0].name

    errors = 0
    characters = 0
    audio_seconds = 0.0
    details = []
    started = time.perf_counter()
    for index, row in enumerate(rows, start=1):
        waveform, sample_rate = sf.read(row["audio_filepath"], dtype="float32")
        if sample_rate != 16000 or waveform.ndim != 1:
            raise RuntimeError(f"unexpected audio format: {row['audio_filepath']}")
        logprobs = session.run(
            [output_name], {input_name: np.ascontiguousarray(waveform[None, :])}
        )[0]
        prediction = decode(np.argmax(logprobs[0], axis=-1), tokens, blank_id)
        reference = row["text"]
        distance = edit_distance(reference, prediction)
        errors += distance
        characters += len(reference)
        audio_seconds += len(waveform) / sample_rate
        details.append(
            {
                "id": row.get("sample_id"),
                "reference": reference,
                "prediction": prediction,
                "character_errors": distance,
                "reference_characters": len(reference),
            }
        )
        if index % 25 == 0:
            print(f"evaluated {index}/{len(rows)}", flush=True)
    elapsed = time.perf_counter() - started
    report = {
        "model": str(args.model.resolve()),
        "model_bytes": args.model.stat().st_size,
        "records": len(rows),
        "audio_hours": audio_seconds / 3600,
        "character_errors": errors,
        "reference_characters": characters,
        "character_error_rate": errors / max(characters, 1),
        "elapsed_seconds": elapsed,
        "cpu_realtime_factor": elapsed / max(audio_seconds, 1e-9),
        "status": "experimental_unverified_evaluation",
        "results": details,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(json.dumps({k: v for k, v in report.items() if k != "results"}, indent=2))
    for result in details:
        if result["id"] == "warsh-yassin-al-jazaery-001-004":
            print(json.dumps({"critical_warsh_check": result}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
