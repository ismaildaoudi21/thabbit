"""Offline constrained CTC alignment against a known token sequence."""

from .aligner import (
    AlignmentError,
    AlignmentResult,
    TokenSpan,
    WordSpan,
    WordTokenSpan,
    ctc_viterbi_align,
)
from .reference import ReferenceSequence, load_reference

__all__ = [
    "AlignmentError",
    "AlignmentResult",
    "ReferenceSequence",
    "TokenSpan",
    "WordSpan",
    "WordTokenSpan",
    "ctc_viterbi_align",
    "load_reference",
]
