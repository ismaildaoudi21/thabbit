#!/usr/bin/env python3
"""Inventory text-detectable tajwid contexts in the bundled Warsh Quran.

This is an engineering audit, not an ijazah or a substitute for talaqqi.  It
records where a rule can be inferred from the encoded letters and marks and
separates those locations from Warsh performance faces that require a chosen
tariq, consistency constraints, stopping context, or acoustic review.
"""

from __future__ import annotations

import argparse
import json
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path


SUKUN = "\u0652"
SHADDA = "\u0651"
# The Warsh font uses both the ordinary Arabic tanwin marks and the three
# Quranic annotation characters below as its positional tanwin glyphs.
TANWIN = {"\u064b", "\u064c", "\u064d", "\u0656", "\u0657", "\u065e"}
SHORT_VOWELS = {"\u064e", "\u064f", "\u0650"}
MADD_MARK = "\u0653"
HAMZA = set("ءأإؤئآ")
ALEF = "ا"
# KFGQPC Quranic signs carried by an initial alif whose hamzah is dropped in
# connected recitation.  They must not be mistaken for hamzat al-qat'.
WASL_SIGNS = {"\u06df", "\u06ea", "\u06ec"}
TATWEEL = "\u0640"
HAMZA_MARKS = {"\u0654", "\u0655"}
# These signs can coexist with a consonant whose vowel/sukun is intentionally
# omitted by the source.  Other combining marks (notably U+06EA on a consonant)
# are pronunciation-bearing in this Warsh font and therefore prevent us from
# treating the consonant as bare/sakin.
NON_VOWEL_ANNOTATIONS = {"\u06d6", "\u06e2"}
NOON_RULES = {
    "ء": "izhar_halqi",
    "ا": "izhar_halqi",
    "ه": "izhar_halqi",
    "ع": "izhar_halqi",
    "ح": "izhar_halqi",
    "غ": "izhar_halqi",
    "خ": "izhar_halqi",
    "ي": "idgham_with_ghunnah",
    "ن": "idgham_with_ghunnah",
    "م": "idgham_with_ghunnah",
    "و": "idgham_with_ghunnah",
    "ل": "idgham_without_ghunnah",
    "ر": "idgham_without_ghunnah",
    "ب": "iqlab",
}
IKHFA_LETTERS = set("تثجدذزسشصضطظفقك")
QALQALAH = set("قطبجد")
SOLAR = set("تثدذرزسشصضطظلن")
MADD_LETTERS = set("اويىے")


def units(value: str) -> list[dict]:
    result: list[dict] = []
    for char in value:
        category = unicodedata.category(char)
        if category.startswith("L"):
            result.append({"base": char, "marks": []})
        elif category.startswith("M") and result:
            result[-1]["marks"].append(char)
    normalized: list[dict] = []
    for unit in result:
        if unit["base"] == TATWEEL:
            if set(unit["marks"]) & HAMZA_MARKS:
                normalized.append({"base": "ء", "marks": unit["marks"]})
            continue
        normalized.append(unit)
    return normalized


def first_unit(word: dict) -> dict | None:
    parsed = units(word["display"])
    return parsed[0] if parsed else None


def has_wasl_sign(unit: dict) -> bool:
    return unit["base"] == ALEF and bool(set(unit["marks"]) & WASL_SIGNS)


def is_hamza_unit(unit: dict) -> bool:
    """Recognize explicit and source-orthographic hamzat al-qat'."""
    if unit["base"] in HAMZA:
        return True
    return unit["base"] == ALEF and not has_wasl_sign(unit)


def is_unvowelled_sakin(unit: dict) -> bool:
    """KFGQPC omits sukūn on many assimilated/hidden nūn and mīm sites."""
    marks = set(unit["marks"])
    if SUKUN in marks:
        return True
    meaningful_marks = marks - NON_VOWEL_ANNOTATIONS
    return not meaningful_marks


def classify_noon(next_base: str, *, same_word: bool) -> str:
    rule = NOON_RULES.get(next_base)
    if rule is None:
        return "ikhfa_haqiqi" if next_base in IKHFA_LETTERS else "unclassified"
    if same_word and next_base in {"ي", "و"}:
        return "izhar_mutlaq_same_word"
    return rule


def is_madd_badal_pair(current: dict, following: dict | None) -> bool:
    if following is None or not is_hamza_unit(current):
        return False
    current_marks = set(current["marks"])
    following_marks = set(following["marks"])
    if following_marks & (SHORT_VOWELS | TANWIN | {SHADDA}):
        return False
    expected = {
        "\u064e": {"ا", "ى"},
        "\u064f": {"و"},
        "\u0650": {"ي", "ے"},
    }
    return any(
        vowel in current_marks and following["base"] in letters
        for vowel, letters in expected.items()
    )


def article_letter(normalized: str) -> str | None:
    """Return the first lexical letter after a definite-article prefix."""
    if normalized.startswith("ال") and len(normalized) > 2:
        return normalized[2]
    if (
        len(normalized) > 3
        and normalized[0] in {"و", "ف", "ب", "ك"}
        and normalized[1:3] == "ال"
    ):
        return normalized[3]
    # li + al loses the alif in connected orthography: lillahi, lil-muttaqin.
    if normalized.startswith("لل") and len(normalized) > 2:
        return normalized[2]
    return None


def site(
    word: dict,
    *,
    rule: str,
    mode: str,
    unit_index: int | None = None,
    next_word: dict | None = None,
) -> dict:
    record = {
        "rule": rule,
        "mode": mode,
        "word_id": word["id"],
        "display": word["display"],
        "normalized": word["normalized"],
    }
    if unit_index is not None:
        record["unit_index"] = unit_index
    if next_word is not None:
        record.update(
            {
                "next_word_id": next_word["id"],
                "next_display": next_word["display"],
                "next_normalized": next_word["normalized"],
            }
        )
    return record


def audit(pack: dict) -> dict:
    detected: dict[str, list[dict]] = defaultdict(list)

    for surah in pack["surahs"]:
        continuous_words = [
            word
            for ayah in surah["ayahs"]
            for word in ayah["words"]
        ]
        ayah_final_ids = {ayah["words"][-1]["id"] for ayah in surah["ayahs"]}

        for word_index, word in enumerate(continuous_words):
            parsed = units(word["display"])
            next_word = (
                continuous_words[word_index + 1]
                if word_index + 1 < len(continuous_words)
                else None
            )
            next_first = first_unit(next_word) if next_word is not None else None

            for index, current in enumerate(parsed):
                marks = set(current["marks"])
                following = parsed[index + 1] if index + 1 < len(parsed) else None

                if current["base"] in {"ن", "م"} and SHADDA in marks:
                    detected["ghunnah_mushaddadah"].append(
                        site(
                            word,
                            rule="ghunnah_mushaddadah",
                            mode="word",
                            unit_index=index,
                        )
                    )

                if (
                    current["base"] == "ن"
                    and is_unvowelled_sakin(current)
                    and following is not None
                ):
                    rule = classify_noon(following["base"], same_word=True)
                    detected[rule].append(
                        site(word, rule=rule, mode="inside_word", unit_index=index)
                    )

                if (
                    current["base"] == "م"
                    and is_unvowelled_sakin(current)
                    and following is not None
                ):
                    rule = (
                        "ikhfa_shafawi"
                        if following["base"] == "ب"
                        else "idgham_shafawi"
                        if following["base"] == "م"
                        else "izhar_shafawi"
                    )
                    detected[rule].append(
                        site(word, rule=rule, mode="inside_word", unit_index=index)
                    )

                if current["base"] in QALQALAH and SUKUN in marks:
                    detected["qalqalah_explicit_sukun"].append(
                        site(
                            word,
                            rule="qalqalah_explicit_sukun",
                            mode="word",
                            unit_index=index,
                        )
                    )

                if current["base"] in MADD_LETTERS and MADD_MARK in marks:
                    later_units = parsed[index + 1 :]
                    if any(is_hamza_unit(unit) for unit in later_units):
                        rule = "madd_muttasil_source_marked"
                    elif index == len(parsed) - 1 and next_first and is_hamza_unit(next_first):
                        rule = "madd_munfasil_source_marked"
                    else:
                        rule = "madd_source_marked_other"
                    detected[rule].append(
                        site(word, rule=rule, mode="word", unit_index=index)
                    )

                if is_madd_badal_pair(current, following):
                    detected["warsh_madd_badal_candidate"].append(
                        site(
                            word,
                            rule="warsh_madd_badal_candidate",
                            mode="word",
                            unit_index=index,
                        )
                    )

            if parsed and next_first is not None:
                final = parsed[-1]
                final_marks = set(final["marks"])
                has_tanwin = bool(final_marks & TANWIN)
                if (
                    final["base"] == "ن" and is_unvowelled_sakin(final)
                ) or has_tanwin:
                    if has_wasl_sign(next_first):
                        rule = "noon_or_tanwin_before_hamzat_wasl_candidate"
                    else:
                        rule = classify_noon(next_first["base"], same_word=False)
                    detected[rule].append(
                        site(
                            word,
                            rule=rule,
                            mode="connected_words",
                            unit_index=len(parsed) - 1,
                            next_word=next_word,
                        )
                    )

                if final["base"] == "م" and is_unvowelled_sakin(final):
                    rule = (
                        "ikhfa_shafawi"
                        if next_first["base"] == "ب"
                        else "idgham_shafawi"
                        if next_first["base"] == "م"
                        else "izhar_shafawi"
                    )
                    detected[rule].append(
                        site(
                            word,
                            rule=rule,
                            mode="connected_words",
                            unit_index=len(parsed) - 1,
                            next_word=next_word,
                        )
                    )

                if word["normalized"].endswith("مو") and is_hamza_unit(next_first):
                    detected["warsh_silat_mim_al_jam_candidate"].append(
                        site(
                            word,
                            rule="warsh_silat_mim_al_jam_candidate",
                            mode="connected_words",
                            next_word=next_word,
                        )
                    )

                if word["normalized"].endswith("هو") and is_hamza_unit(next_first):
                    detected["silat_ha_pronoun_candidate"].append(
                        site(
                            word,
                            rule="silat_ha_pronoun_candidate",
                            mode="connected_words",
                            next_word=next_word,
                        )
                    )

            normalized = word["normalized"]
            lexical_letter = article_letter(normalized)
            if lexical_letter is not None:
                rule = "lam_shamsiyyah" if lexical_letter in SOLAR else "lam_qamariyyah"
                detected[rule].append(site(word, rule=rule, mode="word"))

            if word["id"] in ayah_final_ids and parsed:
                final_base = parsed[-1]["base"]
                if final_base in QALQALAH:
                    detected["qalqalah_on_ayah_stop_candidate"].append(
                        site(word, rule="qalqalah_on_ayah_stop_candidate", mode="waqf")
                    )
                if set(parsed[-1]["marks"]) & TANWIN:
                    detected["tanwin_waqf_change_candidate"].append(
                        site(word, rule="tanwin_waqf_change_candidate", mode="waqf")
                    )

    summary = {name: len(items) for name, items in sorted(detected.items())}
    mode_counts = Counter(item["mode"] for items in detected.values() for item in items)
    return {
        "schema_version": 1,
        "status": "source_derived_inventory_pending_qualified_warsh_review",
        "source_pack_id": pack["packId"],
        "scope": {
            "deterministic_inventory": [
                "noon_sakinah_and_tanwin",
                "mim_sakinah",
                "ghunnah_mushaddadah",
                "explicit_qalqalah",
                "lam_shamsiyyah_and_qamariyyah",
                "source_marked_madd_candidates",
                "selected_waqf_candidates",
            ],
            "warsh_candidate_inventory": [
                "madd_badal",
                "silat_mim_al_jam",
                "silat_ha_pronoun",
            ],
            "not_certified_from_text_alone": [
                "madd_duration_and_correlated_performance_faces",
                "taqlil_and_fath_choice",
                "warsh_ra_tarqiq_and_tafkhim_exceptions",
                "warsh_lam_taghliz_and_tarqiq_exceptions",
                "hamza_tashil_or_ibdal_performance",
                "complete_waqf_and_ibtida",
                "makharij_sifat_and_error_severity",
            ],
        },
        "summary": summary,
        "mode_counts": dict(sorted(mode_counts.items())),
        "sites": dict(sorted(detected.items())),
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
    print(json.dumps({"summary": result["summary"], "mode_counts": result["mode_counts"]}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
