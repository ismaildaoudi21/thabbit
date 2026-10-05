"""Licensed, reviewed audio-manifest loading and split validation."""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

from .normalization import canonicalize_transcript

ALLOWED_SPLITS = frozenset({"train", "validation", "test"})
QIRAAT_ID = "warsh-an-nafi"


class ManifestError(ValueError):
    """Raised when model data does not satisfy the research contract."""


@dataclass(frozen=True, slots=True)
class ManifestRow:
    id: str
    audio_path: Path
    text: str
    split: str
    reciter_id: str
    qiraat: str
    license: str
    verified: bool
    source: str


def load_manifest(
    path: str | Path,
    *,
    require_audio: bool = True,
    require_verified: bool = True,
) -> tuple[ManifestRow, ...]:
    """Load one UTF-8 JSONL manifest and resolve relative audio paths."""

    source_path = Path(path).resolve()
    try:
        lines = source_path.read_text(encoding="utf-8-sig").splitlines()
    except OSError as error:
        raise ManifestError(f"Could not read manifest: {error}") from error

    rows: list[ManifestRow] = []
    seen_ids: set[str] = set()
    for line_number, line in enumerate(lines, start=1):
        if not line.strip():
            continue
        try:
            raw = json.loads(line)
        except json.JSONDecodeError as error:
            raise ManifestError(
                f"Manifest line {line_number} is not valid JSON: {error.msg}."
            ) from error
        if not isinstance(raw, dict):
            raise ManifestError(f"Manifest line {line_number} must be an object.")
        row = _parse_row(
            raw,
            source_path.parent,
            line_number,
            require_verified=require_verified,
        )
        if row.id in seen_ids:
            raise ManifestError(f"Duplicate recording ID: {row.id!r}.")
        if require_audio and not row.audio_path.is_file():
            raise ManifestError(
                f"Audio for {row.id!r} does not exist: {row.audio_path}."
            )
        seen_ids.add(row.id)
        rows.append(row)

    if not rows:
        raise ManifestError("Manifest contains no records.")
    return tuple(rows)


def validate_splits(rows: Iterable[ManifestRow]) -> None:
    """Require all splits and prevent speaker leakage between them."""

    split_speakers: dict[str, set[str]] = {split: set() for split in ALLOWED_SPLITS}
    counts = {split: 0 for split in ALLOWED_SPLITS}
    for row in rows:
        counts[row.split] += 1
        split_speakers[row.split].add(row.reciter_id)
    missing = sorted(split for split, count in counts.items() if count == 0)
    if missing:
        raise ManifestError(f"Manifest is missing split(s): {', '.join(missing)}.")

    for left, right in (("train", "validation"), ("train", "test"), ("validation", "test")):
        overlap = split_speakers[left] & split_speakers[right]
        if overlap:
            values = ", ".join(sorted(overlap))
            raise ManifestError(
                f"Reciter leakage between {left} and {right}: {values}."
            )


def _parse_row(
    raw: dict[str, object],
    base: Path,
    line_number: int,
    *,
    require_verified: bool,
) -> ManifestRow:
    recording_id = _required_string(raw, "id", line_number)
    audio_value = _required_string(raw, "audio", line_number)
    audio_path = Path(audio_value)
    if not audio_path.is_absolute():
        audio_path = (base / audio_path).resolve()
    try:
        text = canonicalize_transcript(_required_string(raw, "text", line_number))
    except (TypeError, ValueError) as error:
        raise ManifestError(f"Line {line_number} has invalid text: {error}") from error
    split = _required_string(raw, "split", line_number)
    if split not in ALLOWED_SPLITS:
        raise ManifestError(
            f"Line {line_number} split must be one of {sorted(ALLOWED_SPLITS)}."
        )
    qiraat = _required_string(raw, "qiraat", line_number)
    if qiraat != QIRAAT_ID:
        raise ManifestError(
            f"Line {line_number} qiraat must be {QIRAAT_ID!r}, got {qiraat!r}."
        )
    verified = raw.get("verified")
    if not isinstance(verified, bool):
        raise ManifestError(f"Line {line_number} verified must be a boolean.")
    if require_verified and verified is not True:
        raise ManifestError(
            f"Line {line_number} must have verified=true after qualified review."
        )
    return ManifestRow(
        id=recording_id,
        audio_path=audio_path,
        text=text,
        split=split,
        reciter_id=_required_string(raw, "reciter_id", line_number),
        qiraat=qiraat,
        license=_required_string(raw, "license", line_number),
        verified=verified,
        source=_required_string(raw, "source", line_number),
    )


def _required_string(raw: dict[str, object], key: str, line_number: int) -> str:
    value = raw.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ManifestError(f"Line {line_number} needs non-empty string {key!r}.")
    return value.strip()
