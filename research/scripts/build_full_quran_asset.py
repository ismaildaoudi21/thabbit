"""Build the source-locked full Quran Warsh asset used by the Flutter app."""

from __future__ import annotations

import argparse
import hashlib
import json
import unicodedata
from collections import defaultdict
from pathlib import Path


EXPECTED_SOURCE_SHA256 = (
    "af16278fdd34c0ef2143dd8463d31c055fd01f1b45cc500a70321bd259269a40"
)
EXPECTED_AYAH_COUNT = 6214
EXPECTED_SURAH_COUNT = 114


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def normalize_display_candidate(text: str) -> str:
    """Mirror the model candidate normalization in ctc_model/full_corpus.py."""

    replacements = {
        0x0670: chr(0x0627),
        0x06E5: chr(0x0648),
        0x06E6: chr(0x064A),
        0x0671: chr(0x0627),
        0x06D2: chr(0x064A),
        0x06CC: chr(0x064A),
    }
    prepared = "".join(
        replacements.get(ord(character), character) for character in text
    )
    output: list[str] = []
    for character in unicodedata.normalize("NFD", prepared):
        category = unicodedata.category(character)
        if category.startswith("M") or character == chr(0x0640):
            continue
        if character.isspace():
            output.append(" ")
        elif category.startswith("L"):
            output.append(character)
    return " ".join(unicodedata.normalize("NFC", "".join(output)).split())


def page_numbers(value: object) -> tuple[int, ...]:
    pages = tuple(int(part) for part in str(value).split("-") if part)
    if not pages:
        raise ValueError(f"Invalid KFGQPC page value: {value!r}")
    return pages


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--fatiha-pack", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--report", required=True, type=Path)
    return parser.parse_args()


def build(source_path: Path, fatiha_path: Path) -> tuple[dict[str, object], dict[str, object]]:
    actual_source_sha256 = sha256(source_path)
    if actual_source_sha256 != EXPECTED_SOURCE_SHA256:
        raise ValueError(
            "KFGQPC source checksum mismatch: "
            f"expected {EXPECTED_SOURCE_SHA256}, got {actual_source_sha256}"
        )

    source = json.loads(source_path.read_text(encoding="utf-8-sig"))
    if not isinstance(source, list) or len(source) != EXPECTED_AYAH_COUNT:
        raise ValueError("Pinned KFGQPC source must contain exactly 6,214 ayahs.")

    fatiha = json.loads(fatiha_path.read_text(encoding="utf-8"))
    basmala_words = [
        {
            "id": f"basmala:{index + 1}",
            "position": index,
            "display": word["display"],
            "normalized": word["normalized"],
        }
        for index, word in enumerate(fatiha["words"])
        if word.get("ayah") is None
    ]
    if len(basmala_words) != 4:
        raise ValueError("The source-locked Fatiha pack must contain four basmala words.")

    grouped: dict[int, list[dict[str, object]]] = defaultdict(list)
    for record in source:
        if not isinstance(record, dict):
            raise ValueError("Every KFGQPC ayah must be an object.")
        grouped[int(record["sura_no"])].append(record)

    if sorted(grouped) != list(range(1, EXPECTED_SURAH_COUNT + 1)):
        raise ValueError("KFGQPC source must contain surahs 1 through 114.")

    surahs: list[dict[str, object]] = []
    word_count = 0
    ids: set[str] = set()
    for surah_number in range(1, EXPECTED_SURAH_COUNT + 1):
        records = sorted(grouped[surah_number], key=lambda item: int(item["aya_no"]))
        ayah_numbers = [int(record["aya_no"]) for record in records]
        if ayah_numbers != list(range(1, len(records) + 1)):
            raise ValueError(f"Surah {surah_number} has non-contiguous ayah numbers.")

        ayahs: list[dict[str, object]] = []
        for record in records:
            ayah_number = int(record["aya_no"])
            words: list[dict[str, object]] = []
            for token in str(record["aya_text"]).split():
                normalized = normalize_display_candidate(token)
                if not normalized:
                    continue
                if " " in normalized:
                    raise ValueError(
                        f"Unexpected multi-word token at {surah_number}:{ayah_number}: {token!r}"
                    )
                word_id = f"{surah_number}:{ayah_number}:{len(words) + 1}"
                if word_id in ids:
                    raise ValueError(f"Duplicate word id: {word_id}")
                ids.add(word_id)
                words.append(
                    {
                        "id": word_id,
                        "position": len(words),
                        "display": token,
                        "normalized": normalized,
                    }
                )
            if not words:
                raise ValueError(f"Ayah {surah_number}:{ayah_number} has no words.")
            word_count += len(words)
            ayahs.append(
                {
                    "number": ayah_number,
                    "juz": int(record["jozz"]),
                    "page": str(record["page"]),
                    "words": words,
                }
            )

        surahs.append(
            {
                "number": surah_number,
                "nameArabic": str(records[0]["sura_name_ar"]).strip(),
                "nameEnglish": str(records[0]["sura_name_en"]).strip(),
                "ayahCount": len(ayahs),
                "startJuz": min(int(record["jozz"]) for record in records),
                "endJuz": max(int(record["jozz"]) for record in records),
                "startPage": min(
                    page for record in records for page in page_numbers(record["page"])
                ),
                "endPage": max(
                    page for record in records for page in page_numbers(record["page"])
                ),
                "hasBasmala": surah_number != 9,
                "ayahs": ayahs,
            }
        )

    pack: dict[str, object] = {
        "schemaVersion": 3,
        "packId": "warsh-nafi-kfgqpc-v10-full-quran",
        "narration": "Warsh an Nafi",
        "sourceStatus": "official_source_pending_qualified_in_app_review",
        "normalizationVersion": "warsh-mvp-v1",
        "normalizationStatus": "preliminary_model_form_pending_review",
        "source": fatiha["source"],
        "counts": {
            "surahs": EXPECTED_SURAH_COUNT,
            "ayahs": EXPECTED_AYAH_COUNT,
            "words": word_count,
        },
        "bismillah": {
            "numbered": False,
            "sourceAyah": "27:30",
            "excludedBeforeSurah": 9,
            "words": basmala_words,
        },
        "surahs": surahs,
    }
    report: dict[str, object] = {
        "packId": pack["packId"],
        "sourceSha256": actual_source_sha256,
        "surahCount": len(surahs),
        "ayahCount": sum(len(surah["ayahs"]) for surah in surahs),
        "wordCount": word_count,
        "basmalaWordCount": len(basmala_words),
        "validation": "passed",
    }
    return pack, report


def main() -> None:
    args = parse_args()
    pack, report = build(args.source, args.fatiha_pack)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(pack, ensure_ascii=False, separators=(",", ":")) + "\n",
        encoding="utf-8",
    )
    report["assetSha256"] = sha256(args.output)
    report["assetBytes"] = args.output.stat().st_size
    args.report.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
