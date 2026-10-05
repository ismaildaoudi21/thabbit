"""Create deterministic speaker-disjoint subsets for an experimental run."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from collections import Counter, defaultdict
from pathlib import Path
from typing import Sequence


def _rank(recording_id: str, seed: int) -> str:
    return hashlib.sha256(f"{seed}:{recording_id}".encode()).hexdigest()


def stratified_sample(
    rows: list[dict[str, object]], limit: int | None, seed: int
) -> list[dict[str, object]]:
    if limit is None or limit >= len(rows):
        return sorted(rows, key=lambda row: str(row["id"]))
    if limit <= 0:
        return []
    groups: dict[int, list[dict[str, object]]] = defaultdict(list)
    for row in rows:
        groups[int(row.get("source_surah", 0))].append(row)
    selected: list[dict[str, object]] = []
    selected_ids: set[str] = set()
    priority = [
        row
        for row in rows
        if row.get("critical_review_checks")
        or int(row.get("source_surah", 0)) in {1, 26, 67}
    ]
    for row in sorted(priority, key=lambda item: _rank(str(item["id"]), seed)):
        if len(selected) >= limit:
            break
        if str(row["id"]) not in selected_ids:
            selected.append(row)
            selected_ids.add(str(row["id"]))
    for surah in sorted(groups):
        if len(selected) >= limit:
            break
        candidates = sorted(
            groups[surah], key=lambda item: _rank(str(item["id"]), seed)
        )
        row = next((item for item in candidates if str(item["id"]) not in selected_ids), None)
        if row is not None:
            selected.append(row)
            selected_ids.add(str(row["id"]))
    remainder = sorted(rows, key=lambda item: _rank(str(item["id"]), seed))
    for row in remainder:
        if len(selected) >= limit:
            break
        if str(row["id"]) not in selected_ids:
            selected.append(row)
            selected_ids.add(str(row["id"]))
    return sorted(selected, key=lambda row: str(row["id"]))


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="warsh-ctc-experimental-split")
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--train-limit", type=int)
    parser.add_argument("--validation-limit", type=int, default=500)
    parser.add_argument("--test-limit", type=int, default=500)
    parser.add_argument("--seed", type=int, default=42)
    return parser


def create_split(
    manifest: Path,
    output: Path,
    *,
    train_limit: int | None,
    validation_limit: int,
    test_limit: int,
    seed: int,
) -> dict[str, object]:
    source = manifest.resolve()
    rows = [json.loads(line) for line in source.read_text(encoding="utf-8").splitlines()]
    by_split = {
        split: [row for row in rows if row.get("split") == split]
        for split in ("train", "validation", "test")
    }
    selected = [
        *stratified_sample(by_split["train"], train_limit, seed),
        *stratified_sample(by_split["validation"], validation_limit, seed),
        *stratified_sample(by_split["test"], test_limit, seed),
    ]
    output = output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    hours: Counter[str] = Counter()
    with output.open("w", encoding="utf-8", newline="\n") as stream:
        for row in selected:
            updated = dict(row)
            audio = Path(str(row["audio"]))
            if not audio.is_absolute():
                audio = (source.parent / audio).resolve()
            updated["audio"] = Path(os.path.relpath(audio, output.parent)).as_posix()
            stream.write(json.dumps(updated, ensure_ascii=False) + "\n")
            preprocess = row.get("audio_preprocess", {})
            if isinstance(preprocess, dict):
                hours[str(row["split"])] += float(preprocess.get("duration_seconds", 0))
    report = {
        "source_manifest": str(source),
        "output_manifest": str(output),
        "seed": seed,
        "records": len(selected),
        "split_records": dict(sorted(Counter(str(row["split"]) for row in selected).items())),
        "split_hours": {key: round(value / 3600, 4) for key, value in sorted(hours.items())},
        "verified_records": sum(row.get("verified") is True for row in selected),
        "status": "experimental_unverified_machine_mapped",
    }
    output.with_suffix(".report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return report


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    report = create_split(
        arguments.manifest,
        arguments.output,
        train_limit=arguments.train_limit,
        validation_limit=arguments.validation_limit,
        test_limit=arguments.test_limit,
        seed=arguments.seed,
    )
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
