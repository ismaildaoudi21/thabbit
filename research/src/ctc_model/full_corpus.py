"""Build a source-locked full EveryAyah Warsh candidate corpus.

The three EveryAyah directories do not share one counting system. Abdul Basit
uses the 6,214-ayah Last-Madinan boundaries, while Ibrahim Al-Dosary and Yassin
Al-Jazaery use 6,236 Kufi boundaries. This module reconstructs exact candidate
segment text from pinned KFGQPC Warsh text plus the pinned Quranpedia mapping.

All output rows remain unverified. Automated mapping and checksum validation do
not replace qualified listening review.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import time
import unicodedata
import urllib.error
import urllib.request
import zipfile
from collections import defaultdict
from dataclasses import dataclass
from datetime import date
from pathlib import Path, PurePosixPath
from typing import Iterable, Sequence

from .normalization import canonicalize_transcript

EVERYAYAH_ROOT = "https://everyayah.com/data/warsh"
KFGQPC_REVISION = "281dbbe8eed1370daa5a023b6cd81655cbfd6473"
KFGQPC_SHA256 = "af16278fdd34c0ef2143dd8463d31c055fd01f1b45cc500a70321bd259269a40"
QIRAAT_MAP_REVISION = "076255281ec6f76241d7e901e27072733d02a18d"
QIRAAT_MAPPING_SHA256 = "440414dcb278f78a3afff6c6b12157d8bb983fe13871c1065c0c900ab224801b"
BOUNDARY_PRIMITIVES_SHA256 = "63f7bed237871b174a342d5a88688302c06929105af8dc3c3810b4e795a7e6f1"
MODEL_NORMALIZATION = "warsh-phonetic-ctc-v2-candidate"
USER_AGENT = "quran-warsh-hifdh-research/0.2"
MP3_NAME = re.compile(r"^(\d{3})(\d{3})\.mp3$")
MD5_LINE = re.compile(r"^([0-9a-fA-F]{32})\s+\*?(\d{6}\.mp3)$")


class FullCorpusError(ValueError):
    """Raised when a pinned source or corpus invariant is violated."""


@dataclass(frozen=True, slots=True)
class FullReciterSource:
    id: str
    name: str
    split: str
    catalog_path: str
    boundary_scheme: str
    expected_catalog_files: int
    excluded_files: tuple[str, ...] = ()

    @property
    def root_url(self) -> str:
        return f"{EVERYAYAH_ROOT}/{self.catalog_path}"


@dataclass(frozen=True, slots=True)
class CandidateWord:
    model: str
    boundary_key: str


@dataclass(frozen=True, slots=True)
class CandidateSegment:
    surah: int
    source_ayah: int
    warsh_ayahs: tuple[int, ...]
    text: str
    partial_target_ayah: bool

    @property
    def filename(self) -> str:
        return f"{self.surah:03d}{self.source_ayah:03d}.mp3"


RECITERS = (
    FullReciterSource(
        id="warsh-abdul-basit",
        name="Abdul Basit (Warsh)",
        split="train",
        catalog_path="warsh_Abdul_Basit_128kbps",
        boundary_scheme="madani-last-with-kufi-surahs-26-and-67",
        expected_catalog_files=6214,
    ),
    FullReciterSource(
        id="warsh-ibrahim-aldosary",
        name="Ibrahim Al-Dosary (Warsh)",
        split="validation",
        catalog_path="warsh_ibrahim_aldosary_128kbps",
        boundary_scheme="kufi",
        expected_catalog_files=6236,
    ),
    FullReciterSource(
        id="warsh-yassin-al-jazaery",
        name="Yassin Al-Jazaery (Warsh)",
        split="test",
        catalog_path="warsh_yassin_al_jazaery_64kbps",
        boundary_scheme="kufi",
        expected_catalog_files=6237,
        excluded_files=("001000.mp3",),
    ),
)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="warsh-ctc-build-full-corpus",
        description="Build the full three-reciter EveryAyah Warsh candidate corpus.",
    )
    parser.add_argument("--warsh-data", required=True, type=Path)
    parser.add_argument("--qiraat-mapping", required=True, type=Path)
    parser.add_argument("--boundary-primitives", required=True, type=Path)
    parser.add_argument("--fatiha-pack", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument(
        "--download",
        action="store_true",
        help="Download bulk ZIPs, validate upstream MD5s, and extract all MP3s.",
    )
    parser.add_argument(
        "--skip-audio-existence-check",
        action="store_true",
        help="Build mapping artifacts without requiring extracted audio.",
    )
    return parser


def normalize_display_candidate(text: str) -> str:
    """Convert KFGQPC display text to an explicit candidate CTC transcript.

    Dagger alif and Quranic small waw/ya become normal long-vowel letters. Other
    combining marks, pause marks, verse numbers, and punctuation are removed.
    This is a phonetic engineering candidate, not an approved scholarly layer.
    """

    replacements = {
        0x0670: chr(0x0627),  # superscript alif -> alif
        0x06E5: chr(0x0648),  # small waw -> waw
        0x06E6: chr(0x064A),  # small ya -> ya
        0x0671: chr(0x0627),  # alif wasla -> alif
        0x06D2: chr(0x064A),  # yeh barree -> yeh
        0x06CC: chr(0x064A),  # Farsi yeh -> Arabic yeh
    }
    prepared = "".join(replacements.get(ord(character), character) for character in text)
    decomposed = unicodedata.normalize("NFD", prepared)
    output: list[str] = []
    for character in decomposed:
        category = unicodedata.category(character)
        if category.startswith("M") or character == chr(0x0640):
            continue
        if character.isspace():
            output.append(" ")
        elif category.startswith("L"):
            output.append(character)
    normalized = " ".join(
        unicodedata.normalize("NFC", "".join(output)).split()
    )
    return normalized


def boundary_key(text: str) -> str:
    """Create a permissive key only for locating counting-system boundaries."""

    prepared = text
    for codepoint in (0x06E5, 0x06E6):
        prepared = prepared.replace(chr(codepoint), "")
    normalized = normalize_display_candidate(prepared)
    folded = normalized.translate(
        str.maketrans(
            {
                chr(0x0627): "",  # rasm may omit ordinary alif
                chr(0x0621): "",  # standalone hamza has no independent rasm
                chr(0x0649): chr(0x064A),
                chr(0x06D2): chr(0x064A),
            }
        )
    )
    while chr(0x064A) * 2 in folded:
        folded = folded.replace(chr(0x064A) * 2, chr(0x064A))
    return folded


def boundary_matches(candidate: str, anchor: str) -> bool:
    """Match a rasm anchor while tolerating one encoded small-vowel mater."""

    if candidate == anchor:
        return True
    return (
        candidate.startswith(anchor)
        and candidate[len(anchor) :] in {chr(0x0648), chr(0x064A)}
    ) or (
        anchor.startswith(candidate)
        and anchor[len(candidate) :] in {chr(0x0648), chr(0x064A)}
    )


def _load_json(path: Path, expected_sha256: str | None = None) -> object:
    if expected_sha256 is not None:
        actual = sha256(path)
        if actual != expected_sha256:
            raise FullCorpusError(
                f"SHA-256 mismatch for {path}: expected {expected_sha256}, got {actual}."
            )
    try:
        return json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, json.JSONDecodeError) as error:
        raise FullCorpusError(f"Could not load {path}: {error}") from error


def load_warsh_words(path: Path) -> dict[tuple[int, int], tuple[CandidateWord, ...]]:
    payload = _load_json(path, KFGQPC_SHA256)
    if not isinstance(payload, list) or len(payload) != 6214:
        raise FullCorpusError("Pinned KFGQPC Warsh data must contain 6,214 ayahs.")
    result: dict[tuple[int, int], tuple[CandidateWord, ...]] = {}
    for raw in payload:
        if not isinstance(raw, dict):
            raise FullCorpusError("Every KFGQPC ayah must be an object.")
        surah = raw.get("sura_no")
        ayah = raw.get("aya_no")
        display = raw.get("aya_text")
        if not isinstance(surah, int) or not isinstance(ayah, int) or not isinstance(display, str):
            raise FullCorpusError("KFGQPC ayah is missing sura_no, aya_no, or aya_text.")
        words: list[CandidateWord] = []
        for token in display.split():
            model = normalize_display_candidate(token)
            if not model:
                continue
            for model_word in model.split():
                words.append(CandidateWord(model_word, boundary_key(token)))
        if not words:
            raise FullCorpusError(f"KFGQPC ayah {surah}:{ayah} has no model words.")
        key = (surah, ayah)
        if key in result:
            raise FullCorpusError(f"Duplicate KFGQPC ayah {surah}:{ayah}.")
        result[key] = tuple(words)
    return result


def load_basmala_words(path: Path) -> tuple[str, ...]:
    payload = _load_json(path)
    if not isinstance(payload, dict) or not isinstance(payload.get("words"), list):
        raise FullCorpusError("Al-Fatihah pack must contain a words array.")
    words = tuple(
        normalize_display_candidate(str(word["display"]))
        for word in payload["words"]
        if isinstance(word, dict) and word.get("ayah") is None
    )
    if len(words) != 4:
        raise FullCorpusError("Al-Fatihah pack must contain the four-word basmala.")
    return words


def build_native_segments(
    ayahs: dict[tuple[int, int], tuple[CandidateWord, ...]],
) -> dict[tuple[int, int], CandidateSegment]:
    result: dict[tuple[int, int], CandidateSegment] = {}
    for (surah, ayah), words in sorted(ayahs.items()):
        result[(surah, ayah)] = CandidateSegment(
            surah=surah,
            source_ayah=ayah,
            warsh_ayahs=(ayah,),
            text=canonicalize_transcript(" ".join(word.model for word in words)),
            partial_target_ayah=False,
        )
    if len(result) != 6214:
        raise FullCorpusError("Native Last-Madinan mapping must produce 6,214 segments.")
    return result


def build_abdul_basit_segments(
    native_segments: dict[tuple[int, int], CandidateSegment],
    kufi_segments: dict[tuple[int, int], CandidateSegment],
) -> dict[tuple[int, int], CandidateSegment]:
    """Reproduce the hybrid boundaries present in EveryAyah's Abdul archive."""

    result = {
        key: segment
        for key, segment in native_segments.items()
        if segment.surah not in {26, 67}
    }
    result.update(
        {
            key: segment
            for key, segment in kufi_segments.items()
            if segment.surah in {26, 67}
        }
    )
    if len(result) != 6214:
        raise FullCorpusError("Abdul Basit hybrid mapping must produce 6,214 segments.")
    return result


def build_kufi_segments(
    ayahs: dict[tuple[int, int], tuple[CandidateWord, ...]],
    mapping_path: Path,
    primitives_path: Path,
    basmala_words: tuple[str, ...],
) -> dict[tuple[int, int], CandidateSegment]:
    mapping = _load_json(mapping_path, QIRAAT_MAPPING_SHA256)
    primitives = _load_json(primitives_path, BOUNDARY_PRIMITIVES_SHA256)
    if not isinstance(mapping, dict) or not isinstance(mapping.get("surahs"), dict):
        raise FullCorpusError("Qiraat mapping must contain a surahs object.")
    if not isinstance(primitives, dict) or not isinstance(primitives.get("surahs"), dict):
        raise FullCorpusError("Boundary primitives must contain a surahs object.")

    pieces: dict[tuple[int, int], list[tuple[int, tuple[str, ...]]]] = defaultdict(list)
    targets_by_source: dict[tuple[int, int], set[int]] = defaultdict(set)
    partial_sources: set[tuple[int, int]] = set()
    expected_sources = 0

    for surah_text, raw_surah in mapping["surahs"].items():
        surah = int(surah_text)
        if not isinstance(raw_surah, dict) or not isinstance(raw_surah.get("ayahs"), dict):
            raise FullCorpusError(f"Mapping surah {surah} is malformed.")
        expected_sources += int(raw_surah["hafs_ayah_count"])
        target_groups: dict[int, list[tuple[int, dict[str, object]]]] = defaultdict(list)
        for source_text, raw_entry in raw_surah["ayahs"].items():
            if not isinstance(raw_entry, dict):
                raise FullCorpusError(f"Mapping entry {surah}:{source_text} is malformed.")
            source_ayah = int(source_text)
            target_values = raw_entry.get("splits_into") or [raw_entry.get("target_ayah")]
            if not isinstance(target_values, list) or not all(
                isinstance(value, int) for value in target_values
            ):
                raise FullCorpusError(f"Mapping entry {surah}:{source_ayah} has bad targets.")
            for target_ayah in target_values:
                target_groups[target_ayah].append((source_ayah, raw_entry))
                targets_by_source[(surah, source_ayah)].add(target_ayah)

        for target_ayah, source_entries in sorted(target_groups.items()):
            target_words = ayahs[(surah, target_ayah)]
            position = 0
            source_entries.sort(key=lambda item: item[0])
            for index, (source_ayah, _entry) in enumerate(source_entries):
                source_key = (surah, source_ayah)
                if surah == 1 and source_ayah == 1:
                    pieces[source_key].append((0, basmala_words))
                    partial_sources.add(source_key)
                    continue
                if index < len(source_entries) - 1:
                    primitive = (
                        primitives["surahs"]
                        .get(str(surah), {})
                        .get(str(source_ayah), {})
                        .get("end")
                    )
                    if not isinstance(primitive, dict) or "kufi" not in primitive.get(
                        "counted_by", []
                    ):
                        raise FullCorpusError(
                            f"Missing Kufi boundary primitive for {surah}:{source_ayah}."
                        )
                    anchor = boundary_key(str(primitive.get("word", "")))
                    hits = [
                        word_index
                        for word_index in range(position, len(target_words))
                        if boundary_matches(target_words[word_index].boundary_key, anchor)
                    ]
                    if not hits:
                        raise FullCorpusError(
                            f"Boundary {surah}:{source_ayah} anchor {anchor!r} not found "
                            f"inside target ayah {target_ayah}."
                        )
                    end = hits[0] + 1
                    partial_sources.add(source_key)
                    partial_sources.add((surah, source_entries[index + 1][0]))
                else:
                    end = len(target_words)
                part = tuple(word.model for word in target_words[position:end])
                if not part:
                    raise FullCorpusError(
                        f"Boundary mapping produced empty text for {surah}:{source_ayah}."
                    )
                pieces[source_key].append((target_ayah, part))
                position = end
            if position != len(target_words):
                raise FullCorpusError(
                    f"Target ayah {surah}:{target_ayah} was not fully consumed."
                )

    if expected_sources != 6236 or len(pieces) != expected_sources:
        raise FullCorpusError(
            f"Kufi mapping must produce 6,236 sources, got {len(pieces)}."
        )

    result: dict[tuple[int, int], CandidateSegment] = {}
    for (surah, source_ayah), raw_parts in sorted(pieces.items()):
        raw_parts.sort(key=lambda item: item[0])
        target_ayahs = tuple(sorted(targets_by_source[(surah, source_ayah)]))
        words = [word for _target, part in raw_parts for word in part]
        result[(surah, source_ayah)] = CandidateSegment(
            surah=surah,
            source_ayah=source_ayah,
            warsh_ayahs=target_ayahs if not (surah == 1 and source_ayah == 1) else (),
            text=canonicalize_transcript(" ".join(words)),
            partial_target_ayah=(surah, source_ayah) in partial_sources,
        )
    return result


def parse_upstream_md5(text: str) -> dict[str, str]:
    result: dict[str, str] = {}
    for line_number, line in enumerate(text.splitlines(), start=1):
        if not line.strip():
            continue
        match = MD5_LINE.fullmatch(line.strip())
        if match is None:
            raise FullCorpusError(f"Malformed upstream MD5 line {line_number}: {line!r}.")
        checksum, filename = match.groups()
        result[filename] = checksum.lower()
    return result


def download_file(url: str, destination: Path, retries: int = 3) -> None:
    """Download a large file atomically, resuming a partial response when supported."""

    if destination.is_file() and destination.stat().st_size > 0:
        return
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial = destination.with_name(destination.name + ".part")
    last_error: Exception | None = None
    for attempt in range(1, retries + 1):
        try:
            offset = partial.stat().st_size if partial.is_file() else 0
            headers = {"User-Agent": USER_AGENT}
            if offset:
                headers["Range"] = f"bytes={offset}-"
            request = urllib.request.Request(url, headers=headers)
            with urllib.request.urlopen(request, timeout=120) as response:
                append = offset > 0 and response.status == 206
                mode = "ab" if append else "wb"
                with partial.open(mode) as stream:
                    while chunk := response.read(4 * 1024 * 1024):
                        stream.write(chunk)
            os.replace(partial, destination)
            return
        except (OSError, urllib.error.URLError) as error:
            last_error = error
            if attempt < retries:
                time.sleep(2 ** (attempt - 1))
    raise FullCorpusError(f"Could not download {url}: {last_error}")


def md5(path: Path) -> str:
    digest = hashlib.md5(usedforsecurity=False)
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def acquire_reciter(reciter: FullReciterSource, output_dir: Path) -> dict[str, str]:
    archive = output_dir / "archives" / f"{reciter.id}.zip"
    checksum_file = output_dir / "archives" / f"{reciter.id}.md5"
    download_file(f"{reciter.root_url}/000_checksum.md5", checksum_file)
    checksums = parse_upstream_md5(checksum_file.read_text(encoding="utf-8-sig"))
    if len(checksums) != reciter.expected_catalog_files:
        raise FullCorpusError(
            f"{reciter.id} checksum catalog has {len(checksums)} files; "
            f"expected {reciter.expected_catalog_files}."
        )
    download_file(f"{reciter.root_url}/000_versebyverse.zip", archive)
    with zipfile.ZipFile(archive) as source_zip:
        bad_member = source_zip.testzip()
        if bad_member is not None:
            raise FullCorpusError(f"ZIP CRC failure in {reciter.id}: {bad_member}.")
        members: dict[str, zipfile.ZipInfo] = {}
        for info in source_zip.infolist():
            basename = PurePosixPath(info.filename).name
            if MP3_NAME.fullmatch(basename):
                if basename in members:
                    raise FullCorpusError(f"Duplicate ZIP member {basename} in {reciter.id}.")
                members[basename] = info
        if set(members) != set(checksums):
            raise FullCorpusError(f"ZIP/checksum member mismatch for {reciter.id}.")
        audio_dir = output_dir / "audio" / reciter.id
        audio_dir.mkdir(parents=True, exist_ok=True)
        for index, (filename, expected_md5) in enumerate(sorted(checksums.items()), start=1):
            destination = audio_dir / filename
            if destination.is_file() and md5(destination) == expected_md5:
                continue
            temporary = destination.with_name(destination.name + ".part")
            with source_zip.open(members[filename]) as source, temporary.open("wb") as target:
                for chunk in iter(lambda: source.read(1024 * 1024), b""):
                    target.write(chunk)
            if md5(temporary) != expected_md5:
                temporary.unlink(missing_ok=True)
                raise FullCorpusError(f"Upstream MD5 mismatch for {reciter.id}/{filename}.")
            os.replace(temporary, destination)
            if index % 500 == 0:
                print(f"{reciter.id}: extracted {index}/{len(checksums)}", flush=True)
    return checksums


def _load_existing_checksums(reciter: FullReciterSource, output_dir: Path) -> dict[str, str]:
    path = output_dir / "archives" / f"{reciter.id}.md5"
    if not path.is_file():
        return {}
    return parse_upstream_md5(path.read_text(encoding="utf-8-sig"))


def build_manifest_rows(
    output_dir: Path,
    abdul_basit_segments: dict[tuple[int, int], CandidateSegment],
    kufi_segments: dict[tuple[int, int], CandidateSegment],
    checksums_by_reciter: dict[str, dict[str, str]],
    *,
    require_audio: bool,
) -> list[dict[str, object]]:
    manifest_path = output_dir / "manifest.full.audit.jsonl"
    rows: list[dict[str, object]] = []
    for reciter in RECITERS:
        segments = (
            abdul_basit_segments
            if reciter.id == "warsh-abdul-basit"
            else kufi_segments
        )
        checksums = checksums_by_reciter.get(reciter.id, {})
        for key, segment in sorted(segments.items()):
            filename = segment.filename
            if filename in reciter.excluded_files:
                continue
            audio_path = output_dir / "audio" / reciter.id / filename
            if require_audio and not audio_path.is_file():
                raise FullCorpusError(f"Missing extracted audio: {audio_path}.")
            upstream_md5 = checksums.get(filename)
            if checksums and upstream_md5 is None:
                raise FullCorpusError(f"Missing upstream checksum for {reciter.id}/{filename}.")
            rows.append(
                {
                    "id": f"{reciter.id}-{segment.surah:03d}-{segment.source_ayah:03d}",
                    "audio": Path(os.path.relpath(audio_path, manifest_path.parent)).as_posix(),
                    "text": segment.text,
                    "split": reciter.split,
                    "reciter_id": reciter.id,
                    "reciter_name": reciter.name,
                    "qiraat": "warsh-an-nafi",
                    "license": (
                        "Recording license not stated by EveryAyah; non-commercial "
                        "experimental research pending rights confirmation"
                    ),
                    "verified": False,
                    "review_status": "machine_mapped_pending_qualified_review",
                    "source": f"{reciter.root_url}/{filename}",
                    "source_provider": "EveryAyah",
                    "source_boundary_scheme": reciter.boundary_scheme,
                    "source_surah": segment.surah,
                    "source_ayah": segment.source_ayah,
                    "target_counting_system": "madani-last",
                    "warsh_ayahs": list(segment.warsh_ayahs),
                    "is_basmala": not segment.warsh_ayahs,
                    "partial_target_ayah": segment.partial_target_ayah,
                    "model_normalization": MODEL_NORMALIZATION,
                    "upstream_md5": upstream_md5,
                    "critical_review_checks": (
                        ["confirm Warsh مَلِكِ (maliki), not Hafs مَالِكِ (maaliki)"]
                        if segment.surah == 1 and 3 in segment.warsh_ayahs
                        else []
                    ),
                }
            )
    expected = 6214 + 6236 + 6236
    if len(rows) != expected:
        raise FullCorpusError(f"Full corpus must contain {expected} rows, got {len(rows)}.")
    return rows


def write_jsonl(rows: Iterable[dict[str, object]], path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows),
        encoding="utf-8",
    )


def main(argv: Sequence[str] | None = None) -> int:
    arguments = build_parser().parse_args(argv)
    try:
        output_dir = arguments.output_dir.resolve()
        ayahs = load_warsh_words(arguments.warsh_data.resolve())
        basmala = load_basmala_words(arguments.fatiha_pack.resolve())
        native = build_native_segments(ayahs)
        kufi = build_kufi_segments(
            ayahs,
            arguments.qiraat_mapping.resolve(),
            arguments.boundary_primitives.resolve(),
            basmala,
        )
        abdul_basit = build_abdul_basit_segments(native, kufi)
        checksums_by_reciter: dict[str, dict[str, str]] = {}
        for reciter in RECITERS:
            if arguments.download:
                checksums_by_reciter[reciter.id] = acquire_reciter(reciter, output_dir)
            else:
                checksums_by_reciter[reciter.id] = _load_existing_checksums(
                    reciter, output_dir
                )
        rows = build_manifest_rows(
            output_dir,
            abdul_basit,
            kufi,
            checksums_by_reciter,
            require_audio=not arguments.skip_audio_existence_check,
        )
        manifest_path = output_dir / "manifest.full.audit.jsonl"
        write_jsonl(rows, manifest_path)
        report = {
            "schema_version": 1,
            "created_on": date.today().isoformat(),
            "records": len(rows),
            "verified_records": 0,
            "training_ready": False,
            "model_normalization": MODEL_NORMALIZATION,
            "split_records": {
                split: sum(row["split"] == split for row in rows)
                for split in ("train", "validation", "test")
            },
            "reciters": [
                {
                    "id": reciter.id,
                    "split": reciter.split,
                    "boundary_scheme": reciter.boundary_scheme,
                    "catalog_files": reciter.expected_catalog_files,
                    "excluded_files": list(reciter.excluded_files),
                }
                for reciter in RECITERS
            ],
            "source_locks": {
                "kfgqpc_revision": KFGQPC_REVISION,
                "kfgqpc_sha256": KFGQPC_SHA256,
                "qiraat_map_revision": QIRAAT_MAP_REVISION,
                "qiraat_mapping_sha256": QIRAAT_MAPPING_SHA256,
                "boundary_primitives_sha256": BOUNDARY_PRIMITIVES_SHA256,
            },
            "manifest": str(manifest_path),
            "blocking_review": (
                "Automated boundary mapping and source checksums are complete candidates; "
                "qualified listening review and recording-rights confirmation remain required."
            ),
        }
        (output_dir / "full_source_report.json").write_text(
            json.dumps(report, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        print(f"Wrote {manifest_path} with {len(rows)} unverified rows", flush=True)
    except (OSError, FullCorpusError, zipfile.BadZipFile) as error:
        raise SystemExit(f"error: {error}") from error
    return 0


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
