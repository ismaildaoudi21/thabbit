#!/usr/bin/env python3
"""Audit KFGQPC Warsh tokens that are vulnerable to grapheme-only ASR.

This is a source-derived engineering audit, not a scholarly qira'at ruling.
It preserves every detected location so reviewers can inspect and refine the
heuristics instead of relying only on aggregate counts.
"""

from __future__ import annotations

import argparse
import json
import re
import unicodedata
from collections import Counter
from pathlib import Path


HAMZAT_WASL_MARKS = {"\u06ea", "\u06ec"}
HAMZA_BASES = set("ءأإؤئآ")
MADD_BASES = set("اوىيے")
LAM_TARIF_NAQL = re.compile(r"^(?:[وف]?(?:ب|ك)?ال|[وف]?لل)ا")


def _without_marks(value: str) -> str:
    return "".join(char for char in value if not unicodedata.category(char).startswith("M"))


def _base_letters(value: str) -> str:
    return "".join(
        char
        for char in value
        if unicodedata.category(char).startswith("L")
    )


def _has_tanwin(value: str) -> bool:
    return any("\u064b" <= char <= "\u064d" for char in value)


def _initial_marks_after_alif(value: str) -> set[str]:
    marks: set[str] = set()
    for char in value[1:]:
        if unicodedata.category(char).startswith("M"):
            marks.add(char)
        else:
            break
    return marks


def audit(pack: dict) -> dict:
    lam_sites: list[dict] = []
    cross_word_sites: list[dict] = []
    vocative_sites: list[dict] = []

    for surah in pack["surahs"]:
        for ayah in surah["ayahs"]:
            words = ayah["words"]
            for index, word in enumerate(words):
                location = f'{surah["number"]}:{ayah["number"]}'
                display = word["display"]
                normalized = word["normalized"]
                display_bases = _without_marks(display)

                # KFGQPC writes the transferred vowel on lām al-ta'rīf and
                # retains a plain alif seat after it. Lexical "ألا" is excluded.
                if normalized != "الا" and LAM_TARIF_NAQL.match(display_bases):
                    lam_sites.append(
                        {
                            "location": location,
                            "word_index": index,
                            "display": display,
                            "normalized": normalized,
                        }
                    )

                # KFGQPC joins vocative yā to its addressee as one lexical
                # token. U+064A U+064E U+0670 is the stable source prefix.
                if display.startswith("يَٰ"):
                    vocative_sites.append(
                        {
                            "location": location,
                            "word_index": index,
                            "display": display,
                            "normalized": normalized,
                        }
                    )

                if index == 0 or not display.startswith("ا"):
                    continue
                if _initial_marks_after_alif(display) & HAMZAT_WASL_MARKS:
                    continue

                previous = words[index - 1]
                previous_bases = _base_letters(previous["display"])
                if not previous_bases:
                    continue
                last = previous_bases[-1]
                has_tanwin = _has_tanwin(previous["display"])
                has_sila = previous["normalized"].endswith(("مو", "هو"))
                if last in HAMZA_BASES or has_sila:
                    continue
                if last in MADD_BASES and not has_tanwin:
                    continue

                cross_word_sites.append(
                    {
                        "location": location,
                        "previous_word_index": index - 1,
                        "current_word_index": index,
                        "previous_display": previous["display"],
                        "previous_normalized": previous["normalized"],
                        "current_display": display,
                        "current_normalized": normalized,
                    }
                )

    lam_counts = Counter(item["normalized"] for item in lam_sites)
    vocative_counts = Counter(item["normalized"] for item in vocative_sites)
    pair_counts = Counter(
        (item["previous_normalized"], item["current_normalized"])
        for item in cross_word_sites
    )
    return {
        "schema_version": 1,
        "status": "source_derived_candidates_pending_qualified_warsh_review",
        "method": {
            "lam_tarif": "KFGQPC display encoding plus lexical ألا exclusion",
            "cross_word": "KFGQPC initial-alif and preceding-letter heuristic",
            "vocatives": "KFGQPC fused يَٰ source prefix",
        },
        "summary": {
            "lam_tarif_naql_occurrences": len(lam_sites),
            "lam_tarif_naql_unique_forms": len(lam_counts),
            "cross_word_naql_candidates": len(cross_word_sites),
            "cross_word_unique_pairs": len(pair_counts),
            "fused_vocative_occurrences": len(vocative_sites),
            "fused_vocative_unique_forms": len(vocative_counts),
        },
        "lam_tarif_form_counts": dict(lam_counts.most_common()),
        "cross_word_pair_counts": [
            {"previous": pair[0], "current": pair[1], "count": count}
            for pair, count in pair_counts.most_common()
        ],
        "fused_vocative_form_counts": dict(vocative_counts.most_common()),
        "lam_tarif_sites": lam_sites,
        "cross_word_sites": cross_word_sites,
        "fused_vocative_sites": vocative_sites,
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pack", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    with args.pack.open("r", encoding="utf-8") as handle:
        pack = json.load(handle)
    result = audit(pack)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", encoding="utf-8", newline="\n") as handle:
        json.dump(result, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
    print(json.dumps(result["summary"], ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
