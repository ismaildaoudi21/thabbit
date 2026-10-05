#!/usr/bin/env python3
"""Convert the project JSONL manifest to NVIDIA NeMo ASR manifests."""

from __future__ import annotations

import argparse
import json
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("output_dir", type=Path)
    args = parser.parse_args()

    source = args.source.resolve()
    output_dir = args.output_dir.resolve()
    output_dir.mkdir(parents=True, exist_ok=True)
    handles = {
        split: (output_dir / f"{split}.jsonl").open("w", encoding="utf-8")
        for split in ("train", "validation", "test")
    }
    counts = {split: 0 for split in handles}
    try:
        with source.open(encoding="utf-8") as input_file:
            for line_number, line in enumerate(input_file, start=1):
                row = json.loads(line)
                split = row.get("split")
                if split not in handles:
                    raise ValueError(f"line {line_number}: unsupported split {split!r}")
                audio_path = (source.parent / row["audio"]).resolve()
                duration = row.get("audio_preprocess", {}).get("duration_seconds")
                if duration is None:
                    duration = row.get("audio_audit", {}).get("duration_seconds")
                if not audio_path.is_file() or not duration or not row.get("text"):
                    raise ValueError(f"line {line_number}: incomplete sample {row.get('id')}")
                record = {
                    "audio_filepath": str(audio_path),
                    "duration": float(duration),
                    "text": row["text"],
                    "sample_id": row["id"],
                }
                handles[split].write(json.dumps(record, ensure_ascii=False) + "\n")
                counts[split] += 1
    finally:
        for handle in handles.values():
            handle.close()

    print(json.dumps(counts, indent=2))


if __name__ == "__main__":
    main()
