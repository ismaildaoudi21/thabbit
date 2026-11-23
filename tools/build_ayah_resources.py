"""Build offline Muyassar and Warsh audio references, without changing Quran text.

Inputs are pinned in sources/ayah_resources. Counting primitives describe the
differences from Kufi numbering; absent boundaries are common to both systems.
This mechanical mapping does not replace qualified textual/listening review.
"""
import hashlib
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / "tools/sources/ayah_resources"
HASHES = {
    "book-boundaries.json": "63f7bed237871b174a342d5a88688302c06929105af8dc3c3810b4e795a7e6f1",
    "muyassar.txt": "184e62046805a824f414b89fe91033729e6e9fbf09e8839224a3ce196dd39c67",
    "abdul-basit.md5": "b10b004697e8193ea7c129ea25dcbd8b95e06adc48b7548cedb523f2c10efbf2",
    "ibrahim.md5": "7d036b8cca25ca6f2e4d1a819141da656e425da360f524df5cf0079db842d7b8",
    "yassin.md5": "52e068c2cfbea7e5209e47363186edf1ccbaf10a2cc5c0c7a2e6979fdb9b62a2",
}


def build():
    for filename, expected in HASHES.items():
        assert hashlib.sha256((SOURCES / filename).read_bytes()).hexdigest() == expected
    texts = {}
    key = None
    for line in (SOURCES / "muyassar.txt").read_text(encoding="utf-8-sig").splitlines():
        if line.startswith("#"):
            key = None
            continue
        match = re.match(r"^(\d+)\|(\d+)\|(.*)$", line)
        if match:
            key = f"{int(match[1])}:{int(match[2])}"
            assert key not in texts
            texts[key] = match[3]
        elif key and line.strip():
            texts[key] += "\n" + line
    assert len(texts) == 6236
    quran = json.loads((ROOT / "assets/quran/warsh/warsh_quran_v10.json").read_text(encoding="utf-8"))
    boundaries = json.loads((SOURCES / "book-boundaries.json").read_text(encoding="utf-8"))["surahs"]
    mappings = {}
    for surah in quran["surahs"]:
        s = surah["number"]
        count = sum(k.startswith(f"{s}:") for k in texts)
        target = 1
        inverse = {a: [] for a in range(1, surah["ayahCount"] + 1)}
        source_targets = {}
        for source in range(1, count + 1):
            if s == 1 and source == 1:  # Numbered basmala in Kufi, unnumbered in Warsh.
                continue
            primitive = boundaries.get(str(s), {}).get(str(source), {})
            targets = [target]
            for internal in primitive.get("internal", []):
                if "madani-last" in internal["counted_by"]:
                    target += 1
                    targets.append(target)
            source_targets[source] = targets
            for a in targets:
                inverse[a].append(source)
            if "end" not in primitive or "madani-last" in primitive["end"]["counted_by"]:
                target += 1
        assert target - 1 == surah["ayahCount"], (s, target - 1, surah["ayahCount"])
        for a, sources in inverse.items():
            assert sources
            context = sorted({w for k in sources for w in source_targets[k]} - {a})
            mappings[f"{s}:{a}"] = {"kufi": sources, "context": context}
    assert len(mappings) == 6214
    catalogues = {}
    for reciter in ("abdul-basit", "ibrahim", "yassin"):
        catalogue = {}
        for line in (SOURCES / f"{reciter}.md5").read_text().splitlines():
            match = re.fullmatch(r"([a-fA-F0-9]{32})\s+\*?(\d{6}\.mp3)", line)
            if match and match[2] != "001000.mp3":
                catalogue[match[2]] = match[1].lower()
        catalogues[reciter] = catalogue
    output = {"version": 1, "texts": texts, "ayahs": mappings, "catalogues": catalogues}
    destination = ROOT / "assets/quran/ayah_resources_v1.json"
    destination.write_text(json.dumps(output, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"Built {len(texts)} commentary entries, {len(mappings)} Warsh mappings; {destination.stat().st_size} bytes")
    print("Audio files:", {k: len(v) for k, v in catalogues.items()})


if __name__ == "__main__":
    build()
