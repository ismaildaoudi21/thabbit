"""Decode and duration-audit an unverified EveryAyah candidate manifest.

This tool deliberately preserves ``verified=false``. Audio integrity checks can
find corrupt or unusable recordings, but they cannot approve Quran text/audio
correspondence in place of a qualified listening review.
"""

from __future__ import annotations

import argparse
import json
import math
import os
from collections import Counter, defaultdict
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Sequence


@dataclass(frozen=True, slots=True)
class AudioAudit:
    index: int
    status: str
    duration_seconds: float | None
    sample_rate_hz: int | None
    channels: int | None
    frames: int | None
    peak: float | None
    error: str | None


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="warsh-ctc-audit-audio",
        description="Decode-audit every recording in an unverified JSONL manifest.",
    )
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--workers", type=int, default=12)
    parser.add_argument("--min-seconds", type=float, default=0.25)
    parser.add_argument("--max-seconds", type=float, default=40.0)
    return parser


def classify_audio(
    *,
    duration_seconds: float,
    peak: float,
    finite: bool,
    min_seconds: float,
    max_seconds: float,
) -> str:
    if not finite or not math.isfinite(peak):
        return "non_finite_audio"
    if peak > 1.001:
        return "peak_out_of_range"
    if duration_seconds < min_seconds:
        return "too_short"
    if duration_seconds > max_seconds:
        return "too_long"
    return "usable_duration_candidate"


def _audit_one(task: tuple[int, str, float, float]) -> AudioAudit:
    index, path_value, min_seconds, max_seconds = task
    try:
        import numpy as np
        import soundfile as sf

        path = Path(path_value)
        info = sf.info(path)
        if info.frames <= 0 or info.samplerate <= 0:
            raise ValueError("empty audio or invalid sample rate")
        peak = 0.0
        finite = True
        decoded_frames = 0
        with sf.SoundFile(path) as stream:
            for block in stream.blocks(blocksize=262_144, dtype="float32", always_2d=True):
                decoded_frames += int(block.shape[0])
                finite = finite and bool(np.isfinite(block).all())
                if block.size:
                    peak = max(peak, float(np.max(np.abs(block))))
        if decoded_frames != info.frames:
            raise ValueError(
                f"decoded frame count {decoded_frames} differs from header {info.frames}"
            )
        duration = info.frames / info.samplerate
        status = classify_audio(
            duration_seconds=duration,
            peak=peak,
            finite=finite,
            min_seconds=min_seconds,
            max_seconds=max_seconds,
        )
        return AudioAudit(
            index=index,
            status=status,
            duration_seconds=duration,
            sample_rate_hz=info.samplerate,
            channels=info.channels,
            frames=info.frames,
            peak=peak,
            error=None,
        )
    except Exception as error:  # report each bad file instead of stopping the corpus
        return AudioAudit(index, "decode_error", None, None, None, None, None, str(error))


def audit_manifest(
    manifest: Path,
    output_dir: Path,
    *,
    workers: int,
    min_seconds: float,
    max_seconds: float,
) -> dict[str, object]:
    if workers <= 0:
        raise ValueError("workers must be positive")
    if min_seconds < 0 or min_seconds >= max_seconds:
        raise ValueError("invalid duration bounds")
    source = manifest.resolve()
    rows = [
        json.loads(line)
        for line in source.read_text(encoding="utf-8-sig").splitlines()
        if line.strip()
    ]
    if not rows or not all(isinstance(row, dict) for row in rows):
        raise ValueError("manifest must contain JSON objects")
    tasks: list[tuple[int, str, float, float]] = []
    for index, row in enumerate(rows):
        audio = row.get("audio")
        if not isinstance(audio, str) or not audio:
            raise ValueError(f"manifest row {index + 1} has no audio path")
        path = Path(audio)
        if not path.is_absolute():
            path = (source.parent / path).resolve()
        tasks.append((index, str(path), min_seconds, max_seconds))

    output_dir.mkdir(parents=True, exist_ok=True)
    audited_path = output_dir / "manifest.audio-audited.jsonl"
    usable_path = output_dir / "manifest.experimental-duration-filtered.jsonl"
    failures_path = output_dir / "audio_failures.jsonl"
    counts: Counter[str] = Counter()
    per_reciter: dict[str, Counter[str]] = defaultdict(Counter)
    durations: dict[str, float] = defaultdict(float)
    usable_count = 0

    with (
        ProcessPoolExecutor(max_workers=workers) as executor,
        audited_path.open("w", encoding="utf-8", newline="\n") as audited_stream,
        usable_path.open("w", encoding="utf-8", newline="\n") as usable_stream,
        failures_path.open("w", encoding="utf-8", newline="\n") as failure_stream,
    ):
        for completed, audit in enumerate(executor.map(_audit_one, tasks, chunksize=16), 1):
            row = dict(rows[audit.index])
            row["audio"] = Path(
                os.path.relpath(tasks[audit.index][1], audited_path.parent)
            ).as_posix()
            row["audio_audit"] = {
                "status": audit.status,
                "duration_seconds": audit.duration_seconds,
                "sample_rate_hz": audit.sample_rate_hz,
                "channels": audit.channels,
                "frames": audit.frames,
                "peak": audit.peak,
                "error": audit.error,
                "qualified_text_audio_review": False,
            }
            audited_stream.write(json.dumps(row, ensure_ascii=False) + "\n")
            reciter = str(row.get("reciter_id", "unknown"))
            counts[audit.status] += 1
            per_reciter[reciter][audit.status] += 1
            if audit.duration_seconds is not None:
                durations[reciter] += audit.duration_seconds
            if audit.status == "usable_duration_candidate":
                usable_stream.write(json.dumps(row, ensure_ascii=False) + "\n")
                usable_count += 1
            else:
                failure_stream.write(json.dumps(row, ensure_ascii=False) + "\n")
            if completed % 500 == 0:
                print(f"Decoded {completed}/{len(rows)}", flush=True)

    report: dict[str, object] = {
        "manifest": str(source),
        "total_rows": len(rows),
        "usable_duration_candidate_rows": usable_count,
        "verified_rows": sum(row.get("verified") is True for row in rows),
        "duration_contract_seconds": {"minimum": min_seconds, "maximum": max_seconds},
        "status_counts": dict(sorted(counts.items())),
        "per_reciter": {
            reciter: {
                "status_counts": dict(sorted(reciter_counts.items())),
                "hours": round(durations[reciter] / 3600, 4),
            }
            for reciter, reciter_counts in sorted(per_reciter.items())
        },
        "outputs": {
            "audited_manifest": str(audited_path),
            "experimental_duration_filtered_manifest": str(usable_path),
            "failures": str(failures_path),
        },
        "warning": (
            "All rows remain unverified. Decode and duration checks do not establish "
            "correct Warsh text/audio correspondence or recording rights."
        ),
    }
    report_path = output_dir / "audio_audit_report.json"
    report_path.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return report


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        report = audit_manifest(
            arguments.manifest,
            arguments.output_dir,
            workers=arguments.workers,
            min_seconds=arguments.min_seconds,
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
