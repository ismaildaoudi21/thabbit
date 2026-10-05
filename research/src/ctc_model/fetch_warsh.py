"""Fetch the source-locked Al-Fatihah Warsh audit corpus.

The upstream directories do not all use the same ayah boundaries. This importer
therefore supports Al-Fatihah only and applies an acoustically audited mapping
per reciter. Extending it requires explicit, reviewed source mappings.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import time
import urllib.error
import urllib.request
from collections import defaultdict
from dataclasses import dataclass
from datetime import date
from pathlib import Path
from typing import Iterable, Sequence

from .normalization import canonicalize_transcript

API_BASE_URL = "https://alfurqan.online/api/v1"
API_DOCUMENTATION_URL = "https://github.com/NextTokens/quranapi"
EVERYAYAH_WARSH_URL = "https://everyayah.com/data/warsh/"
QIRAAT_MAP_URL = "https://github.com/quranpedia/qiraat-ayah-map"
QIRAAT_MAP_REVISION = "076255281ec6f76241d7e901e27072733d02a18d"
SUPPORTED_SURAH = 1
USER_AGENT = "quran-warsh-hifdh-research/0.1"


class WarshFetchError(ValueError):
    """Raised when source data cannot satisfy the audit-corpus contract."""


@dataclass(frozen=True, slots=True)
class ReciterSource:
    id: str
    name: str
    split: str
    upstream_path: str
    boundary_scheme: str


@dataclass(frozen=True, slots=True)
class AudioSegment:
    """One Kufi-indexed source file and its spoken Last-Madinan content."""

    source_ayah: int
    warsh_ayahs: tuple[int, ...]


# The three upstream directories do not share one Al-Fatihah boundary scheme.
# These mappings were independently identified with the pinned Arabic CTC base
# model and remain unverified until qualified listening review.
NATIVE_WARSH_SEGMENTS = (
    *(AudioSegment(source_ayah=ayah, warsh_ayahs=(ayah,)) for ayah in range(1, 8)),
)
BASMALA_NUMBERED_SEGMENTS = (
    AudioSegment(source_ayah=1, warsh_ayahs=()),
    AudioSegment(source_ayah=2, warsh_ayahs=(1,)),
    AudioSegment(source_ayah=3, warsh_ayahs=(2,)),
    AudioSegment(source_ayah=4, warsh_ayahs=(3,)),
    AudioSegment(source_ayah=5, warsh_ayahs=(4,)),
    AudioSegment(source_ayah=6, warsh_ayahs=(5,)),
    AudioSegment(source_ayah=7, warsh_ayahs=(6, 7)),
)
BOUNDARY_SCHEMES = {
    "native-warsh": NATIVE_WARSH_SEGMENTS,
    "basmala-numbered": BASMALA_NUMBERED_SEGMENTS,
}


RECITERS = (
    ReciterSource(
        id="warsh-abdul-basit",
        name="Abdul Basit (Warsh)",
        split="train",
        upstream_path="warsh/warsh_Abdul_Basit_128kbps",
        boundary_scheme="native-warsh",
    ),
    ReciterSource(
        id="warsh-ibrahim-aldosary",
        name="Ibrahim Al-Dosary (Warsh)",
        split="validation",
        upstream_path="warsh/warsh_ibrahim_aldosary_128kbps",
        boundary_scheme="basmala-numbered",
    ),
    ReciterSource(
        id="warsh-yassin-al-jazaery",
        name="Yassin Al-Jazaery (Warsh)",
        split="test",
        upstream_path="warsh/warsh_yassin_al_jazaery_64kbps",
        boundary_scheme="basmala-numbered",
    ),
)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="warsh-ctc-fetch-fatiha",
        description=(
            "Download three verse-level Warsh Al-Fatihah recitations and create "
            "a provenance-rich audit manifest."
        ),
    )
    parser.add_argument("--quran-pack", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument(
        "--overwrite",
        action="store_true",
        help="Redownload files even when an existing MP3 passes integrity checks",
    )
    parser.add_argument(
        "--retries",
        type=int,
        default=3,
        help="Download attempts per file (default: 3)",
    )
    return parser


def load_fatiha_transcripts(quran_pack: str | Path) -> dict[int, str]:
    """Build basmala plus seven Warsh ayah transcripts from the text pack."""

    pack_path = Path(quran_pack)
    try:
        payload = json.loads(pack_path.read_text(encoding="utf-8-sig"))
    except (OSError, json.JSONDecodeError) as error:
        raise WarshFetchError(f"Could not read Quran pack: {error}") from error
    if not isinstance(payload, dict) or not isinstance(payload.get("words"), list):
        raise WarshFetchError("Quran pack must contain a words array.")
    if payload.get("packId") != "warsh-nafi-kfgqpc-v10-al-fatiha":
        raise WarshFetchError("Importer only accepts the pinned KFGQPC Al-Fatihah pack.")

    grouped: dict[int, list[str]] = defaultdict(list)
    for raw_word in payload["words"]:
        if not isinstance(raw_word, dict):
            raise WarshFetchError("Every Quran-pack word must be an object.")
        ayah = raw_word.get("ayah")
        if ayah is None:
            ayah = 0  # EveryAyah source file 001001 is the basmala.
        normalized = raw_word.get("normalized")
        if not isinstance(ayah, int) or not isinstance(normalized, str):
            raise WarshFetchError("Every numbered word needs integer ayah and model text.")
        grouped[ayah].append(canonicalize_transcript(normalized))

    if set(grouped) != set(range(0, 8)):
        raise WarshFetchError("Pinned Al-Fatihah pack must contain basmala and ayahs 1-7.")
    transcripts = {
        ayah: canonicalize_transcript(" ".join(grouped[ayah]))
        for ayah in range(0, 8)
    }
    if transcripts[3].split()[0] != "ملك" or "مالك" in transcripts[3].split():
        raise WarshFetchError("Warsh regression failed: Al-Fatihah must contain ملك, not مالك.")
    return transcripts


def recording_id(reciter_id: str, ayah: int) -> str:
    return f"{reciter_id}-001-{ayah:03d}"


def audio_url(reciter_id: str, ayah: int) -> str:
    if ayah not in range(1, 8):
        raise WarshFetchError("This importer is intentionally limited to Al-Fatihah 1:1-7.")
    return f"{API_BASE_URL}/audio/{reciter_id}/surah/1/ayah/{ayah}"


def segment_transcript(segment: AudioSegment, transcripts: dict[int, str]) -> str:
    """Return exactly the words expected in one source-specific audio segment."""

    transcript_ayahs = segment.warsh_ayahs or (0,)
    try:
        parts = [transcripts[ayah] for ayah in transcript_ayahs]
    except KeyError as error:
        raise WarshFetchError(
            f"Text pack is missing mapped Warsh ayah {error.args[0]}."
        ) from error
    return canonicalize_transcript(" ".join(parts))


def download_audio(
    url: str,
    destination: Path,
    *,
    overwrite: bool = False,
    retries: int = 3,
) -> tuple[str, int]:
    """Download one MP3 atomically and return its SHA-256 and size."""

    if retries < 1:
        raise WarshFetchError("retries must be at least 1.")
    if destination.is_file() and not overwrite:
        _validate_mp3(destination)
        return _sha256(destination), destination.stat().st_size

    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = destination.with_name(destination.name + ".part")
    last_error: Exception | None = None
    for attempt in range(1, retries + 1):
        try:
            request = urllib.request.Request(
                url,
                headers={"User-Agent": USER_AGENT, "Accept": "audio/mpeg"},
            )
            with urllib.request.urlopen(request, timeout=60) as response:
                content_type = response.headers.get_content_type()
                if content_type not in {"audio/mpeg", "audio/mp3", "application/octet-stream"}:
                    raise WarshFetchError(
                        f"Unexpected content type {content_type!r} for {url}."
                    )
                with temporary.open("wb") as stream:
                    while chunk := response.read(1024 * 1024):
                        stream.write(chunk)
            _validate_mp3(temporary)
            os.replace(temporary, destination)
            return _sha256(destination), destination.stat().st_size
        except (OSError, urllib.error.URLError, WarshFetchError) as error:
            last_error = error
            temporary.unlink(missing_ok=True)
            if attempt < retries:
                time.sleep(2 ** (attempt - 1))
    raise WarshFetchError(f"Could not download {url}: {last_error}")


def build_manifest_rows(
    transcripts: dict[int, str],
    audio_metadata: dict[str, tuple[Path, str, int]],
    manifest_path: Path,
) -> list[dict[str, object]]:
    """Create deterministic rows; content remains unreviewed by default."""

    rows: list[dict[str, object]] = []
    for reciter in RECITERS:
        segments = BOUNDARY_SCHEMES[reciter.boundary_scheme]
        for segment in segments:
            source_ayah = segment.source_ayah
            item_id = recording_id(reciter.id, source_ayah)
            try:
                path, checksum, byte_count = audio_metadata[item_id]
            except KeyError as error:
                raise WarshFetchError(f"Missing downloaded audio metadata for {item_id}.") from error
            rows.append(
                {
                    "id": item_id,
                    "audio": Path(os.path.relpath(path, manifest_path.parent)).as_posix(),
                    "text": segment_transcript(segment, transcripts),
                    "split": reciter.split,
                    "reciter_id": reciter.id,
                    "reciter_name": reciter.name,
                    "qiraat": "warsh-an-nafi",
                    "license": (
                        "Recording license not stated by EveryAyah; local use restricted "
                        "to non-commercial research pending rights confirmation"
                    ),
                    "api_code_license": "MIT",
                    "verified": False,
                    "review_status": "source_locked_pending_audio_transcript_review",
                    "source": audio_url(reciter.id, source_ayah),
                    "source_provider": "EveryAyah via Alfurqan Audio API",
                    "upstream_path": (
                        f"{reciter.upstream_path}/{SUPPORTED_SURAH:03d}{source_ayah:03d}.mp3"
                    ),
                    "audio_sha256": checksum,
                    "audio_bytes": byte_count,
                    "surah": SUPPORTED_SURAH,
                    "source_boundary_scheme": reciter.boundary_scheme,
                    "source_ayah": source_ayah,
                    "target_counting_system": "madani-last",
                    "warsh_ayahs": list(segment.warsh_ayahs),
                    "is_basmala": not segment.warsh_ayahs,
                    "critical_review_checks": (
                        ["confirm Warsh مَلِكِ (maliki), not Hafs مَالِكِ (maaliki)"]
                        if 3 in segment.warsh_ayahs
                        else []
                    ),
                    "transcript_pack": "warsh-nafi-kfgqpc-v10-al-fatiha",
                    "numbering_note": (
                        "Source-specific Al-Fatihah boundary mapping inferred by the "
                        "pinned Arabic CTC diagnostic; qualified listening is still required."
                    ),
                }
            )
    return rows


def write_jsonl(rows: Iterable[dict[str, object]], path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows),
        encoding="utf-8",
    )


def _validate_mp3(path: Path) -> None:
    size = path.stat().st_size
    if size < 1024:
        raise WarshFetchError(f"Audio is unexpectedly small ({size} bytes): {path}.")
    with path.open("rb") as stream:
        header = stream.read(4096)
    has_id3 = header.startswith(b"ID3")
    has_frame_sync = any(
        header[index] == 0xFF and header[index + 1] & 0xE0 == 0xE0
        for index in range(len(header) - 1)
    )
    if not (has_id3 or has_frame_sync):
        raise WarshFetchError(f"File does not look like MP3 audio: {path}.")


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        transcripts = load_fatiha_transcripts(arguments.quran_pack)
        output_dir = arguments.output_dir.resolve()
        manifest_path = output_dir / "manifest.audit.jsonl"
        audio_metadata: dict[str, tuple[Path, str, int]] = {}
        for reciter in RECITERS:
            for segment in BOUNDARY_SCHEMES[reciter.boundary_scheme]:
                source_ayah = segment.source_ayah
                item_id = recording_id(reciter.id, source_ayah)
                destination = output_dir / "audio" / reciter.id / f"001{source_ayah:03d}.mp3"
                checksum, byte_count = download_audio(
                    audio_url(reciter.id, source_ayah),
                    destination,
                    overwrite=arguments.overwrite,
                    retries=arguments.retries,
                )
                audio_metadata[item_id] = (destination, checksum, byte_count)
                print(f"{item_id}: {byte_count} bytes sha256={checksum}", flush=True)

        rows = build_manifest_rows(transcripts, audio_metadata, manifest_path)
        write_jsonl(rows, manifest_path)
        report = {
            "schema_version": 1,
            "created_on": date.today().isoformat(),
            "scope": "Seven Al-Fatihah source files per reciter; includes basmala where numbered",
            "records": len(rows),
            "reciters": [
                {
                    "id": reciter.id,
                    "name": reciter.name,
                    "split": reciter.split,
                    "boundary_scheme": reciter.boundary_scheme,
                }
                for reciter in RECITERS
            ],
            "api_documentation": API_DOCUMENTATION_URL,
            "everyayah_source": EVERYAYAH_WARSH_URL,
            "qiraat_map": QIRAAT_MAP_URL,
            "qiraat_map_revision": QIRAAT_MAP_REVISION,
            "quran_pack": str(arguments.quran_pack.resolve()),
            "manifest": str(manifest_path),
            "verified_records": 0,
            "training_ready": False,
            "blocking_review": (
                "Listen to and approve every audio/transcript pair, then create the "
                "separate training manifest with verified=true."
            ),
            "numbering_warning": (
                "The three directories differ: Abdul Basit uses native Warsh 1-7 "
                "boundaries; Ibrahim and Yassin use source 1 for the basmala and "
                "source 7 for Warsh ayahs 6-7 combined. Do not extrapolate raw "
                "filename joins to other surahs or reciters."
            ),
        }
        (output_dir / "source_report.json").write_text(
            json.dumps(report, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"Wrote {manifest_path}", flush=True)
    except (OSError, WarshFetchError) as error:
        parser.error(str(error))
    return 0


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
