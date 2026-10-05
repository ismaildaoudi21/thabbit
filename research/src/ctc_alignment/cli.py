"""Command-line interface for offline CTC forced alignment."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Sequence

import numpy as np

from .aligner import AlignmentError, ctc_viterbi_align
from .reference import load_reference


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="ctc-align",
        description="Align saved CTC log probabilities to a known reference.",
    )
    parser.add_argument(
        "--emissions",
        required=True,
        type=Path,
        help=".npy matrix or .npz archive containing log_probabilities",
    )
    parser.add_argument(
        "--reference",
        required=True,
        type=Path,
        help="Reference JSON containing vocabulary, blank ID, and words",
    )
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument(
        "--frame-shift-ms",
        type=float,
        default=None,
        help="Optional acoustic frame shift used to emit millisecond boundaries",
    )
    parser.add_argument("--pretty", action="store_true")
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        emissions = _load_emissions(arguments.emissions)
        reference = load_reference(arguments.reference)
        result = ctc_viterbi_align(
            emissions,
            reference.target_tokens,
            reference.blank_token_id,
            reference.word_token_spans,
        )
        payload = {
            "schema_version": 1,
            "emissions": str(arguments.emissions),
            "reference": str(arguments.reference),
            "blank_token_id": reference.blank_token_id,
            "target_tokens": list(reference.target_tokens),
            "frame_shift_ms": arguments.frame_shift_ms,
            "alignment": result.to_dict(arguments.frame_shift_ms),
        }
        arguments.output.parent.mkdir(parents=True, exist_ok=True)
        arguments.output.write_text(
            json.dumps(
                payload,
                ensure_ascii=False,
                indent=2 if arguments.pretty else None,
                separators=None if arguments.pretty else (",", ":"),
            )
            + "\n",
            encoding="utf-8",
        )
    except (AlignmentError, OSError, ValueError) as error:
        parser.error(str(error))
    return 0


def entrypoint() -> None:
    raise SystemExit(main())


def _load_emissions(path: Path) -> np.ndarray:
    try:
        loaded = np.load(path, allow_pickle=False)
    except (OSError, ValueError) as error:
        raise AlignmentError(f"Could not load emissions: {error}") from error
    if isinstance(loaded, np.lib.npyio.NpzFile):
        try:
            if "log_probabilities" in loaded.files:
                return np.asarray(loaded["log_probabilities"], dtype=np.float64)
            if len(loaded.files) == 1:
                return np.asarray(loaded[loaded.files[0]], dtype=np.float64)
            raise AlignmentError(
                "NPZ emissions need a log_probabilities array or exactly one array."
            )
        finally:
            loaded.close()
    return np.asarray(loaded, dtype=np.float64)
