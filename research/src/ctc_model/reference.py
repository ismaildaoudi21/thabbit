"""Build an aligner reference from the source-locked Quran word pack."""

from __future__ import annotations

import json
from pathlib import Path

from .vocabulary import CtcVocabulary, WORD_DELIMITER_TOKEN


def build_reference(
    quran_pack_path: str | Path,
    vocabulary: CtcVocabulary,
) -> dict[str, object]:
    source = Path(quran_pack_path)
    try:
        pack = json.loads(source.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise ValueError(f"Could not read Quran pack: {error}") from error
    if not isinstance(pack, dict) or not isinstance(pack.get("words"), list):
        raise ValueError("Quran pack must contain a words list.")

    output_words: list[dict[str, object]] = []
    for index, raw in enumerate(pack["words"]):
        if not isinstance(raw, dict):
            raise ValueError(f"Quran word {index} must be an object.")
        word_id = raw.get("id")
        display = raw.get("display")
        normalized = raw.get("normalized")
        if not all(isinstance(value, str) and value for value in (word_id, display, normalized)):
            raise ValueError(f"Quran word {index} has incomplete text fields.")
        tokens = vocabulary.encode(str(normalized))
        if vocabulary.delimiter_id in tokens:
            raise ValueError(f"Quran word {word_id!r} contains whitespace.")
        output_words.append(
            {
                "id": word_id,
                "display": display,
                "normalized": normalized,
                "tokens": tokens,
            }
        )

    return {
        "schema_version": 1,
        "pack_id": pack.get("packId"),
        "normalization_version": vocabulary.normalization_version,
        "blank_token_id": vocabulary.blank_id,
        "word_separator_token": WORD_DELIMITER_TOKEN,
        "vocabulary": vocabulary.token_to_id,
        "words": output_words,
    }


def write_reference(payload: dict[str, object], path: str | Path) -> None:
    destination = Path(path)
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
