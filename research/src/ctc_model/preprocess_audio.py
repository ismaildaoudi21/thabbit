"""Convert candidate MP3 recordings to deterministic 16 kHz mono PCM WAV."""

from __future__ import annotations

import argparse
import json
import os
import subprocess
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Sequence

from .audio import SAMPLE_RATE_HZ


@dataclass(frozen=True, slots=True)
class Conversion:
    index: int
    status: str
    output: str | None
    duration_seconds: float | None
    error: str | None


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="warsh-ctc-preprocess-audio",
        description="Convert an audio-audited candidate manifest to 16 kHz mono WAV.",
    )
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--workers", type=int, default=12)
    parser.add_argument("--max-seconds", type=float, default=40.0)
    return parser


def _convert(task: tuple[int, str, str, float]) -> Conversion:
    index, source_value, output_value, max_seconds = task
    source = Path(source_value)
    output = Path(output_value)
    temporary = output.with_suffix(".wav.part")
    try:
        import soundfile as sf

        output.parent.mkdir(parents=True, exist_ok=True)
        command = [
            "ffmpeg",
            "-v",
            "error",
            "-nostdin",
            "-y",
            "-i",
            str(source),
            "-map_metadata",
            "-1",
            "-ac",
            "1",
            "-ar",
            str(SAMPLE_RATE_HZ),
            "-c:a",
            "pcm_s16le",
            "-f",
            "wav",
            str(temporary),
        ]
        completed = subprocess.run(command, capture_output=True, text=True, timeout=300)
        if completed.returncode != 0:
            raise ValueError(completed.stderr.strip() or "ffmpeg failed")
        info = sf.info(temporary)
        duration = info.frames / info.samplerate
        if info.samplerate != SAMPLE_RATE_HZ or info.channels != 1 or info.frames <= 0:
            raise ValueError("converted WAV violates the 16 kHz mono PCM contract")
        if duration > max_seconds:
            temporary.unlink(missing_ok=True)
            return Conversion(index, "too_long_after_conversion", None, duration, None)
        os.replace(temporary, output)
        return Conversion(index, "converted", str(output), duration, None)
    except Exception as error:
        temporary.unlink(missing_ok=True)
        return Conversion(index, "conversion_error", None, None, str(error))


def preprocess(
    manifest: Path,
    output_dir: Path,
    *,
    workers: int,
    max_seconds: float,
) -> dict[str, object]:
    if workers <= 0 or max_seconds <= 0:
        raise ValueError("workers and max-seconds must be positive")
    source_manifest = manifest.resolve()
    rows = [
        json.loads(line)
        for line in source_manifest.read_text(encoding="utf-8-sig").splitlines()
        if line.strip()
    ]
    output_dir = output_dir.resolve()
    audio_root = output_dir / "audio-16k-mono"
    tasks: list[tuple[int, str, str, float]] = []
    skipped: dict[int, Conversion] = {}
    for index, row in enumerate(rows):
        audit = row.get("audio_audit", {})
        duration = audit.get("duration_seconds") if isinstance(audit, dict) else None
        if isinstance(duration, (int, float)) and duration > max_seconds:
            skipped[index] = Conversion(index, "too_long", None, float(duration), None)
            continue
        source = Path(str(row["audio"]))
        if not source.is_absolute():
            source = (source_manifest.parent / source).resolve()
        reciter = str(row.get("reciter_id", "unknown"))
        output = audio_root / reciter / f"{row['id']}.wav"
        tasks.append((index, str(source), str(output), max_seconds))

    results = dict(skipped)
    with ThreadPoolExecutor(max_workers=workers) as executor:
        for completed, result in enumerate(executor.map(_convert, tasks), 1):
            results[result.index] = result
            if completed % 500 == 0:
                print(f"Converted {completed}/{len(tasks)}", flush=True)

    manifest_path = output_dir / "manifest.experimental-preprocessed.jsonl"
    failures_path = output_dir / "preprocess_failures.jsonl"
    counts: Counter[str] = Counter()
    durations: Counter[str] = Counter()
    with (
        manifest_path.open("w", encoding="utf-8", newline="\n") as manifest_stream,
        failures_path.open("w", encoding="utf-8", newline="\n") as failure_stream,
    ):
        for index, row in enumerate(rows):
            result = results[index]
            counts[result.status] += 1
            reciter = str(row.get("reciter_id", "unknown"))
            if result.status == "converted" and result.output is not None:
                updated = dict(row)
                updated["audio"] = Path(
                    os.path.relpath(result.output, manifest_path.parent)
                ).as_posix()
                updated["audio_preprocess"] = {
                    "status": "ffmpeg-converted",
                    "sample_rate_hz": SAMPLE_RATE_HZ,
                    "channels": 1,
                    "encoding": "pcm_s16le",
                    "duration_seconds": result.duration_seconds,
                    "source_audio": row["audio"],
                }
                manifest_stream.write(json.dumps(updated, ensure_ascii=False) + "\n")
                durations[reciter] += float(result.duration_seconds or 0.0)
            else:
                failed = dict(row)
                failed["preprocess_failure"] = {
                    "status": result.status,
                    "duration_seconds": result.duration_seconds,
                    "error": result.error,
                }
                failure_stream.write(json.dumps(failed, ensure_ascii=False) + "\n")

    report: dict[str, object] = {
        "source_manifest": str(source_manifest),
        "total_rows": len(rows),
        "converted_rows": counts["converted"],
        "status_counts": dict(sorted(counts.items())),
        "hours_by_reciter": {
            key: round(value / 3600, 4) for key, value in sorted(durations.items())
        },
        "output_manifest": str(manifest_path),
        "failures": str(failures_path),
        "verified_rows": 0,
        "warning": "Preprocessing does not replace qualified text/audio review.",
    }
    (output_dir / "preprocess_report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return report


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        report = preprocess(
            arguments.manifest,
            arguments.output_dir,
            workers=arguments.workers,
            max_seconds=arguments.max_seconds,
        )
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(json.dumps(report, ensure_ascii=False, indent=2), flush=True)
    return 0


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
