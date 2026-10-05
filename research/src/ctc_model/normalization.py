"""Minimal, explicit transcript canonicalization.

This module deliberately does not derive model text from Mushaf display text.
Qualified reviewers must approve the model transcript stored in each manifest.
"""

from __future__ import annotations

import unicodedata

NORMALIZATION_VERSION = "warsh-ctc-char-v1"


def canonicalize_transcript(value: str) -> str:
    """Normalize Unicode and whitespace without changing Quranic characters."""

    if not isinstance(value, str):
        raise TypeError("Transcript must be a string.")
    normalized = unicodedata.normalize("NFC", value)
    if any(unicodedata.category(character) == "Cc" for character in normalized):
        raise ValueError("Transcript contains a control character.")
    normalized = " ".join(normalized.split())
    if not normalized:
        raise ValueError("Transcript must not be empty.")
    return normalized
