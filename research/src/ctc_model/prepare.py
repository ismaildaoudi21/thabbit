"""Validate licensed data and create versioned CTC vocabulary artifacts."""

from __future__ import annotations

import argparse
import json
from collections import Counter
from pathlib import Path
from typing import Sequence

from .manifest import ManifestError, load_manifest, validate_splits
from .normalization import NORMALIZATION_VERSION
from .reference import build_reference, write_reference
from .vocabulary import CtcVocabulary


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="warsh-ctc-prepare",
        description="Validate a Warsh audio manifest and build model artifacts.",
    )
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument(
        "--quran-pack",
        type=Path,
        help="Optional Quran word pack used to generate an aligner reference",
    )
    parser.add_argument(
        "--skip-audio-existence-check",
        action="store_true",
        help="Only for manifest/schema development; never use for a real run",
    )
    parser.add_argument(
        "--allow-unverified-experimental",
        action="store_true",
        help="Build explicitly experimental artifacts without claiming scholarly review",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        rows = load_manifest(
            arguments.manifest,
            require_audio=not arguments.skip_audio_existence_check,
            require_verified=not arguments.allow_unverified_experimental,
        )
        validate_splits(rows)
        vocabulary = CtcVocabulary.build(row.text for row in rows)
        arguments.output_dir.mkdir(parents=True, exist_ok=True)
        vocabulary.save(arguments.output_dir / "vocab.json")

        report = {
            "schema_version": 1,
            "normalization_version": NORMALIZATION_VERSION,
            "manifest": str(arguments.manifest.resolve()),
            "recordings": len(rows),
            "dataset_status": (
                "experimental_unverified"
                if any(not row.verified for row in rows)
                else "qualified_review_verified"
            ),
            "split_recordings": dict(sorted(Counter(row.split for row in rows).items())),
            "split_reciters": {
                split: len({row.reciter_id for row in rows if row.split == split})
                for split in ("train", "validation", "test")
            },
            "licenses": dict(sorted(Counter(row.license for row in rows).items())),
            "vocabulary_size": len(vocabulary.token_to_id),
            "blank_token_id": vocabulary.blank_id,
            "word_delimiter_token_id": vocabulary.delimiter_id,
        }
        (arguments.output_dir / "dataset_report.json").write_text(
            json.dumps(report, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        if arguments.quran_pack is not None:
            reference = build_reference(arguments.quran_pack, vocabulary)
            write_reference(reference, arguments.output_dir / "reference.json")
    except (ManifestError, OSError, ValueError) as error:
        parser.error(str(error))
    return 0


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
